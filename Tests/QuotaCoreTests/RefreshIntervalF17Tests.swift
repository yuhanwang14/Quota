import Foundation
import Testing
@testable import QuotaCore

@Suite("F17 Refresh Interval & Non-Blocking Polling")
struct RefreshIntervalF17Tests {
    @Test("Default poll intervals and stale thresholds match F17 specification")
    func defaultsAndStaleThresholds() throws {
        let prefs = UserPreferences()
        #expect(prefs.ocxPollIntervalSeconds == 10)
        #expect(prefs.agyPollIntervalSeconds == 30)
        #expect(UserPreferences.allowedPollIntervals == [5, 10, 30])

        let snapshot = CoordinatorSnapshot()
        #expect(snapshot.ocxAccounts.staleAfterSeconds == 30)
        #expect(snapshot.agyAccounts.staleAfterSeconds == 90)

        #expect(CoordinatorSnapshot.accountStaleAfter(for: 5) == 30)
        #expect(CoordinatorSnapshot.accountStaleAfter(for: 10) == 30)
        #expect(CoordinatorSnapshot.accountStaleAfter(for: 30) == 90)
        #expect(CoordinatorSnapshot.accountStaleAfter(for: .nan) == 30)
    }

    @Test("PreferencesStore migrates legacy poll intervals and retired menu bar modes, writing back valid ones")
    func preferencesMigrationAndWriteBack() throws {
        let retiredMenuBarMode = #"{"displayDirection":"used","menuBarMode":"iconAndPercent","hasCustomizedPins":true,"pinnedAccountIDs":["ocx:openai:1"]}"#
        let decodedRetired = try JSONDecoder().decode(UserPreferences.self, from: Data(retiredMenuBarMode.utf8))
        #expect(decodedRetired.menuBarMode == .providerRings)
        #expect(decodedRetired.displayDirection == .used)
        #expect(decodedRetired.pinnedAccountIDs == ["ocx:openai:1"])
        #expect(decodedRetired.capacityMultiplierOverrides.isEmpty)

        let dualRingsMode = #"{"menuBarMode":"dualRings"}"#
        let decodedDualRings = try JSONDecoder().decode(UserPreferences.self, from: Data(dualRingsMode.utf8))
        #expect(decodedDualRings.menuBarMode == .dualRings)
        #expect(MenuBarMode.allCases == [.providerRings, .numberedRings, .dualRings, .logoAndTokens])

        let withOverride = UserPreferences(capacityMultiplierOverrides: ["ocx:anthropic2:team": 6.25])
        let roundTripped = try JSONDecoder().decode(UserPreferences.self, from: JSONEncoder().encode(withOverride))
        #expect(roundTripped.capacityMultiplierOverrides == ["ocx:anthropic2:team": 6.25])

        let suiteName = "com.yuhanwang.quota.tests.f17.\(UUID().uuidString)"
        let key = "prefs"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = PreferencesStore(suiteName: suiteName, preferencesKey: key)

        let emptyLoaded = store.load()
        #expect(emptyLoaded.ocxPollIntervalSeconds == 10)
        #expect(emptyLoaded.agyPollIntervalSeconds == 30)
        #expect(defaults.data(forKey: key) == nil)

        var legacy = UserPreferences(
            displayDirection: .used,
            menuBarMode: .numberedRings,
            hasCustomizedPins: true,
            pinnedAccountIDs: ["ocx:openai:1"],
            ocxPollIntervalSeconds: 120,
            agyPollIntervalSeconds: 300
        )
        store.save(legacy)
        let migratedLegacy = store.load()
        #expect(migratedLegacy.ocxPollIntervalSeconds == 10)
        #expect(migratedLegacy.agyPollIntervalSeconds == 30)
        #expect(migratedLegacy.displayDirection == .used)
        #expect(migratedLegacy.menuBarMode == .numberedRings)
        #expect(migratedLegacy.hasCustomizedPins == true)
        #expect(migratedLegacy.pinnedAccountIDs == ["ocx:openai:1"])

        let persistedLegacyData = try #require(defaults.data(forKey: key))
        let persistedLegacy = try JSONDecoder().decode(UserPreferences.self, from: persistedLegacyData)
        #expect(persistedLegacy.ocxPollIntervalSeconds == 10)
        #expect(persistedLegacy.agyPollIntervalSeconds == 30)

        legacy.ocxPollIntervalSeconds = 15
        legacy.agyPollIntervalSeconds = 900
        store.save(legacy)
        let migratedUnknown = store.load()
        #expect(migratedUnknown.ocxPollIntervalSeconds == 10)
        #expect(migratedUnknown.agyPollIntervalSeconds == 30)

        let persistedUnknownData = try #require(defaults.data(forKey: key))
        let persistedUnknown = try JSONDecoder().decode(UserPreferences.self, from: persistedUnknownData)
        #expect(persistedUnknown.ocxPollIntervalSeconds == 10)
        #expect(persistedUnknown.agyPollIntervalSeconds == 30)

        let partialMigration = UserPreferences(
            ocxPollIntervalSeconds: 5,
            agyPollIntervalSeconds: 60
        )
        store.save(partialMigration)
        let migratedPartial = store.load()
        #expect(migratedPartial.ocxPollIntervalSeconds == 5)
        #expect(migratedPartial.agyPollIntervalSeconds == 30)
        let persistedPartialData = try #require(defaults.data(forKey: key))
        let persistedPartial = try JSONDecoder().decode(UserPreferences.self, from: persistedPartialData)
        #expect(persistedPartial.ocxPollIntervalSeconds == 5)
        #expect(persistedPartial.agyPollIntervalSeconds == 30)

        let validPair = UserPreferences(ocxPollIntervalSeconds: 30, agyPollIntervalSeconds: 5)
        store.save(validPair)
        let rawBeforeValidLoad = try #require(defaults.data(forKey: key))
        let loadedValid = store.load()
        #expect(loadedValid.ocxPollIntervalSeconds == 30)
        #expect(loadedValid.agyPollIntervalSeconds == 5)
        #expect(defaults.data(forKey: key) == rawBeforeValidLoad)

        let partialJSON = Data("{\"displayDirection\":\"used\"}".utf8)
        defaults.set(partialJSON, forKey: key)
        let migratedMissingKeys = store.load()
        #expect(migratedMissingKeys.displayDirection == .used)
        #expect(migratedMissingKeys.ocxPollIntervalSeconds == 10)
        #expect(migratedMissingKeys.agyPollIntervalSeconds == 30)
        let persistedMissingData = try #require(defaults.data(forKey: key))
        let persistedMissing = try JSONDecoder().decode(UserPreferences.self, from: persistedMissingData)
        #expect(persistedMissing.ocxPollIntervalSeconds == 10)
        #expect(persistedMissing.agyPollIntervalSeconds == 30)
    }

    @Test("5-second interval due timing, 2x power/sleep multiplier, and backoff work with injected clock")
    func fiveSecondDueTimingAndPowerMultiplier() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("f17-timing-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let clock = F17MutableClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let mockOcx = F17MockOcxClient()
        let mockAgy = F17MockAgyClient()

        let prefs = UserPreferences(ocxPollIntervalSeconds: 5, agyPollIntervalSeconds: 30)
        let coordinator = makeCoordinator(
            tempDir: tempDir,
            preferences: prefs,
            ocxClient: mockOcx,
            agyClient: mockAgy,
            clock: clock
        )

        let initialSnap = await coordinator.currentSnapshot()
        #expect(initialSnap.ocxAccounts.staleAfterSeconds == 30)
        #expect(initialSnap.agyAccounts.staleAfterSeconds == 90)

        await coordinator.performBackgroundPollTick()
        #expect(await mockOcx.callCount == 1)
        #expect(await mockAgy.callCount == 1)

        clock.advance(by: 4.9)
        await coordinator.performBackgroundPollTick()
        #expect(await mockOcx.callCount == 1)
        #expect(await mockAgy.callCount == 1)

        clock.advance(by: 0.1)
        await coordinator.performBackgroundPollTick()
        #expect(await mockOcx.callCount == 2)
        #expect(await mockAgy.callCount == 1)

        clock.advance(by: 24.9)
        await coordinator.performBackgroundPollTick()
        #expect(await mockOcx.callCount == 3)
        #expect(await mockAgy.callCount == 1)

        clock.advance(by: 0.1)
        await coordinator.performBackgroundPollTick()
        #expect(await mockOcx.callCount == 3)
        #expect(await mockAgy.callCount == 2)

        let snapAt30 = await coordinator.currentSnapshot()
        let ocxFetched = try #require(snapAt30.ocxAccounts.fetchedAt)
        #expect(snapAt30.ocxAccounts.freshness(now: ocxFetched.addingTimeInterval(29)) == .fresh)
        if case .stale = snapAt30.ocxAccounts.freshness(now: ocxFetched.addingTimeInterval(31)) {
        } else {
            Issue.record("Expected stale after 31s on 5s poll interval")
        }

        clock.advance(by: 5.0)
        await coordinator.performBackgroundPollTick()
        #expect(await mockOcx.callCount == 4)

        await coordinator.setPowerCondition(isLowPower: true, isScreenAsleep: false)
        clock.advance(by: 5.0)
        await coordinator.performBackgroundPollTick()
        #expect(await mockOcx.callCount == 4)

        clock.advance(by: 5.0)
        await coordinator.performBackgroundPollTick()
        #expect(await mockOcx.callCount == 5)

        await coordinator.setPowerCondition(isLowPower: false, isScreenAsleep: true)
        clock.advance(by: 9.9)
        await coordinator.performBackgroundPollTick()
        #expect(await mockOcx.callCount == 5)

        clock.advance(by: 0.1)
        await coordinator.performBackgroundPollTick()
        #expect(await mockOcx.callCount == 6)

        await coordinator.setPowerCondition(isLowPower: false, isScreenAsleep: false)
        await mockOcx.setShouldFail(true)
        clock.advance(by: 5.0)
        await coordinator.performBackgroundPollTick()
        #expect(await mockOcx.callCount == 7)

        clock.advance(by: 4.9)
        await coordinator.performBackgroundPollTick()
        #expect(await mockOcx.callCount == 7)

        clock.advance(by: 0.1)
        await coordinator.performBackgroundPollTick()
        #expect(await mockOcx.callCount == 8)

        clock.advance(by: 9.9)
        await coordinator.performBackgroundPollTick()
        #expect(await mockOcx.callCount == 8)

        await mockOcx.setShouldFail(false)
        clock.advance(by: 0.1)
        await coordinator.performBackgroundPollTick()
        #expect(await mockOcx.callCount == 9)
    }

    @Test("Slow agy never blocks ocx and each source allows at most one in-flight request")
    func slowAgyDoesNotBlockOcxAndSkipsDuplicateInFlight() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("f17-nonblock-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let clock = F17MutableClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let mockOcx = F17MockOcxClient()
        let mockAgy = F17MockAgyClient()

        let agyEntered = F17SignalStream()
        let agyGate = F17AsyncGate()
        await mockAgy.setGate(agyGate)
        await mockAgy.setOnStart {
            agyEntered.signal()
        }

        let coordinator = makeCoordinator(
            tempDir: tempDir,
            preferences: UserPreferences(ocxPollIntervalSeconds: 5, agyPollIntervalSeconds: 30),
            ocxClient: mockOcx,
            agyClient: mockAgy,
            clock: clock
        )

        let firstBatch = await coordinator.launchDueBackgroundRefreshes()
        #expect(firstBatch.count == 2)

        await firstBatch[0].value
        await agyEntered.waitOne()

        let snapWhileAgySlow = await coordinator.currentSnapshot()
        #expect(snapWhileAgySlow.ocxAccounts.value?.first?.displayName == "DemoPool")
        #expect(snapWhileAgySlow.agyAccounts.isRefreshing == true)
        #expect(await mockOcx.callCount == 1)
        #expect(await mockAgy.callCount == 1)

        clock.advance(by: 1.0)
        await coordinator.performBackgroundPollTick()
        #expect(await mockOcx.callCount == 1)
        #expect(await mockAgy.callCount == 1)

        clock.advance(by: 4.0)
        await coordinator.performBackgroundPollTick()
        #expect(await mockOcx.callCount == 2)
        #expect(await mockAgy.callCount == 1)

        let ocxEntered = F17SignalStream()
        let ocxGate = F17AsyncGate()
        await mockOcx.setGate(ocxGate)
        await mockOcx.setOnStart {
            ocxEntered.signal()
        }

        clock.advance(by: 5.0)
        let thirdBatch = await coordinator.launchDueBackgroundRefreshes()
        #expect(thirdBatch.count == 1)
        await ocxEntered.waitOne()

        let duplicateBatch = await coordinator.launchDueBackgroundRefreshes()
        #expect(duplicateBatch.isEmpty)
        #expect(await mockOcx.callCount == 3)
        #expect(await mockAgy.callCount == 1)

        await ocxGate.open()
        await agyGate.open()
        for task in thirdBatch {
            await task.value
        }
        await firstBatch[1].value

        #expect(await mockOcx.callCount == 3)
        #expect(await mockAgy.callCount == 1)
        let finalSnap = await coordinator.currentSnapshot()
        #expect(finalSnap.agyAccounts.isRefreshing == false)
        #expect(finalSnap.ocxAccounts.isRefreshing == false)
    }

    @Test("startBackgroundLoop does not block ocx initial publish behind slow agy")
    func startBackgroundLoopNonBlockingColdStart() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("f17-loop-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let clock = F17MutableClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let mockOcx = F17MockOcxClient()
        let mockAgy = F17MockAgyClient()
        let agyEntered = F17SignalStream()
        let agyGate = F17AsyncGate()
        await mockAgy.setGate(agyGate)
        await mockAgy.setOnStart {
            agyEntered.signal()
        }

        let coordinator = makeCoordinator(
            tempDir: tempDir,
            preferences: UserPreferences(ocxPollIntervalSeconds: 5, agyPollIntervalSeconds: 30),
            ocxClient: mockOcx,
            agyClient: mockAgy,
            clock: clock
        )

        await coordinator.startBackgroundLoop()
        await agyEntered.waitOne()

        let midSnap = await coordinator.currentSnapshot()
        #expect(midSnap.ocxAccounts.value?.first?.displayName == "DemoPool")
        #expect(midSnap.agyAccounts.isRefreshing == true)
        #expect(await mockOcx.callCount == 1)
        #expect(await mockAgy.callCount == 1)

        await coordinator.stopBackgroundLoop()
        await agyGate.open()
    }

    @Test("onPanelOpened uses configured per-source refresh intervals and updatePreferences refreshes staleAfterSeconds")
    func onPanelOpenedAndUpdatePreferences() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("f17-panel-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let clock = F17MutableClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let mockOcx = F17MockOcxClient()
        let mockAgy = F17MockAgyClient()

        let coordinator = makeCoordinator(
            tempDir: tempDir,
            preferences: UserPreferences(ocxPollIntervalSeconds: 5, agyPollIntervalSeconds: 10),
            ocxClient: mockOcx,
            agyClient: mockAgy,
            clock: clock
        )

        await coordinator.performBackgroundPollTick()
        #expect(await mockOcx.callCount == 1)
        #expect(await mockAgy.callCount == 1)

        clock.advance(by: 4.0)
        await coordinator.onPanelOpened(activeTab: .quota, usageRange: .today)
        #expect(await mockOcx.callCount == 1)
        #expect(await mockAgy.callCount == 1)

        clock.advance(by: 1.0)
        await coordinator.onPanelOpened(activeTab: .quota, usageRange: .today)
        #expect(await mockOcx.callCount == 2)
        #expect(await mockAgy.callCount == 1)

        clock.advance(by: 5.0)
        await coordinator.onPanelOpened(activeTab: .quota, usageRange: .today)
        #expect(await mockOcx.callCount == 3)
        #expect(await mockAgy.callCount == 2)

        await coordinator.updatePreferences(UserPreferences(ocxPollIntervalSeconds: 30, agyPollIntervalSeconds: 5))
        let updated = await coordinator.currentSnapshot()
        #expect(updated.ocxAccounts.staleAfterSeconds == 90)
        #expect(updated.agyAccounts.staleAfterSeconds == 30)
    }

    private func makeCoordinator(
        tempDir: URL,
        preferences: UserPreferences,
        ocxClient: any OcxDataClient,
        agyClient: any AgyDataClient,
        clock: F17MutableClock
    ) -> RefreshCoordinator {
        RefreshCoordinator(
            preferences: preferences,
            ocxClient: ocxClient,
            agyClient: agyClient,
            codexReader: CodexHistoryReader(databasePath: tempDir.appendingPathComponent("codex.sqlite").path),
            claudeReader: ClaudeHistoryReader(filePath: tempDir.appendingPathComponent("claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: tempDir.appendingPathComponent("agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: []),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: tempDir.appendingPathComponent("state.vscdb").path,
                aiTrackingDbPath: tempDir.appendingPathComponent("ai.db").path
            ),
            cacheStore: SnapshotCacheStore(fileURL: tempDir.appendingPathComponent("snapshot.json")),
            nowProvider: { clock.now }
        )
    }
}

private final class F17MutableClock: @unchecked Sendable {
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

private actor F17AsyncGate {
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
}

private final class F17SignalStream: @unchecked Sendable {
    private let stream: AsyncStream<Void>
    private let continuation: AsyncStream<Void>.Continuation

    init() {
        let pair = AsyncStream<Void>.makeStream()
        self.stream = pair.stream
        self.continuation = pair.continuation
    }

    func signal() {
        continuation.yield()
    }

    func waitOne() async {
        var iter = stream.makeAsyncIterator()
        _ = await iter.next()
    }
}

private actor F17MockOcxClient: OcxDataClient {
    var callCount = 0
    var shouldFail = false
    private var gate: F17AsyncGate?
    private var onStart: (@Sendable () -> Void)?

    func setShouldFail(_ fail: Bool) {
        shouldFail = fail
    }

    func setGate(_ gate: F17AsyncGate?) {
        self.gate = gate
    }

    func setOnStart(_ hook: (@Sendable () -> Void)?) {
        self.onStart = hook
    }

    func fetchAccounts(refresh: Bool) async throws -> [QuotaAccount] {
        callCount += 1
        onStart?()
        if let gate {
            await gate.wait()
        }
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

private actor F17MockAgyClient: AgyDataClient {
    var callCount = 0
    private var gate: F17AsyncGate?
    private var onStart: (@Sendable () -> Void)?

    func setGate(_ gate: F17AsyncGate?) {
        self.gate = gate
    }

    func setOnStart(_ hook: (@Sendable () -> Void)?) {
        self.onStart = hook
    }

    func fetchAccounts() async throws -> [QuotaAccount] {
        callCount += 1
        onStart?()
        if let gate {
            await gate.wait()
        }
        return [
            QuotaAccount(
                id: "agy:1",
                source: .agy,
                provider: .antigravity,
                accountKind: .modelGroup,
                displayName: "Gemini",
                isActive: true,
                health: .healthy,
                primaryWindows: [
                    QuotaWindow(id: "fiveHour", label: "5小时", kind: .fiveHour, metric: .utilization(usedFraction: 0.2))
                ]
            )
        ]
    }

    func fetchAccounts(for extraAccount: AgyExtraAccount) async throws -> [QuotaAccount] {
        throw SourceError.binaryNotFound(tool: "agy")
    }
}
