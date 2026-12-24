import Foundation
import os
import Testing
@testable import Quota
@testable import QuotaCore

@Suite("Startup cache offload and updater eligibility caching")
struct AppStoreStartupAndUpdaterTests {
    @Test("AppStore loads cached snapshot off main thread and preserves loading state until hydrated")
    @MainActor
    func startupCacheLoadsOffMainThread() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("quota-appstore-startup-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let suiteName = "quota-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefsStore = PreferencesStore(suiteName: suiteName)
        let cacheStore = SnapshotCacheStore(fileURL: root.appendingPathComponent("snapshot.json"))
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        let cachedAccount = QuotaAccount(
            id: "ocx:openai:cached",
            source: .ocx,
            provider: .openai,
            accountKind: .codexPool,
            displayName: "CachedStartupPool",
            isActive: true,
            primaryWindows: []
        )
        let rolloutSummary = CodexRolloutHistorySummary(
            cutoffDate: nil,
            totals: CodexRolloutTotals(
                requests: 1,
                nonCachedInputTokens: 100,
                outputTokens: 50,
                cacheReadTokens: 0,
                cacheWriteTokens: 0,
                reasoningTokens: 0,
                estimatedCostUsd: 0.01
            ),
            span: DateSpan(start: "2026-12-01", end: "2026-12-01"),
            threadCount: 1,
            mainThreadCount: 1,
            subagentThreadCount: 0,
            straddlingThreadCount: 0,
            resolvedFileCount: 1,
            models: [],
            dailyByDate: [],
            events: [
                CodexRolloutEvent(
                    timestamp: now.addingTimeInterval(-3600).timeIntervalSince1970,
                    model: "gpt-5.3-codex",
                    nonCachedInputTokens: 100,
                    cachedInputTokens: 0,
                    cacheWriteTokens: 0,
                    outputTokens: 50,
                    reasoningOutputTokens: 0
                )
            ]
        )
        let cache = AppSnapshotCache(
            savedAt: now,
            ocxAccounts: SourceFetchState(value: [cachedAccount], fetchedAt: now),
            agyAccounts: SourceFetchState(),
            ocxUsageToday: SourceFetchState(),
            codexTokenHistory: SourceFetchState(value: rolloutSummary, fetchedAt: now)
        )
        try cacheStore.save(cache)

        try fm.createDirectory(at: root.appendingPathComponent(".codex", isDirectory: true), withIntermediateDirectories: true)

        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: StartupStubOcxClient(),
            agyClient: StartupStubAgyClient(),
            codexReader: CodexHistoryReader(homeDirectory: root.path),
            codexRolloutReader: CodexRolloutReader(homeDirectory: root.path),
            claudeReader: ClaudeHistoryReader(filePath: root.appendingPathComponent("missing-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: root.appendingPathComponent("missing-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: []),
            agyAccountDiscovery: AgyAccountDiscovery(homeDirectory: root.path),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: root.appendingPathComponent("missing-state.vscdb").path,
                aiTrackingDbPath: root.appendingPathComponent("missing-tracking.db").path
            ),
            cacheStore: cacheStore
        )

        let store = AppStore(
            preferencesStore: prefsStore,
            cacheStore: cacheStore,
            defaults: defaults,
            coordinator: coordinator,
            localController: LocalModelController(readLog: { _ in nil }),
            clientController: ClientHistoryController { zone, _ in ClientUsageHistory(timeZone: zone) }
        )

        #expect(store.snapshot.ocxAccounts.value == nil)
        #expect(store.snapshot.codexTokenHistory.value == nil)
        #expect(store.snapshot.ocxAccounts.isRefreshing == true)
        #expect(store.snapshot.agyAccounts.isRefreshing == true)
        #expect(store.snapshot.ocxUsageToday.isRefreshing == true)

        store.start()
        defer { store.stop() }

        let deadline = Date().addingTimeInterval(3)
        while store.snapshot.ocxAccounts.value == nil && Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }

        #expect(store.snapshot.ocxAccounts.value?.first?.displayName == "CachedStartupPool")
        #expect(store.snapshot.codexTokenHistory.value?.totals.nonCachedInputTokens == 100)
        #expect(store.snapshot.codexTokenHistory.value?.totals.outputTokens == 50)
    }

    @Test("AppStore cold start without cache keeps loading state until probe finishes")
    @MainActor
    func coldStartWithoutCachePreservesLoadingState() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("quota-appstore-cold-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let suiteName = "quota-cold-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefsStore = PreferencesStore(suiteName: suiteName)
        let cacheStore = SnapshotCacheStore(fileURL: root.appendingPathComponent("missing-snapshot.json"))

        try fm.createDirectory(at: root.appendingPathComponent(".codex", isDirectory: true), withIntermediateDirectories: true)

        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: StartupStubOcxClient(),
            agyClient: StartupStubAgyClient(),
            codexReader: CodexHistoryReader(homeDirectory: root.path),
            codexRolloutReader: CodexRolloutReader(homeDirectory: root.path),
            claudeReader: ClaudeHistoryReader(filePath: root.appendingPathComponent("missing-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: root.appendingPathComponent("missing-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: []),
            agyAccountDiscovery: AgyAccountDiscovery(homeDirectory: root.path),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: root.appendingPathComponent("missing-state.vscdb").path,
                aiTrackingDbPath: root.appendingPathComponent("missing-tracking.db").path
            ),
            cacheStore: cacheStore
        )

        let store = AppStore(
            preferencesStore: prefsStore,
            cacheStore: cacheStore,
            defaults: defaults,
            coordinator: coordinator,
            localController: LocalModelController(readLog: { _ in nil }),
            clientController: ClientHistoryController { zone, _ in ClientUsageHistory(timeZone: zone) }
        )

        #expect(store.snapshot.ocxAccounts.isRefreshing == true)
        #expect(store.snapshot.ocxUsageToday.isRefreshing == true)

        store.start()
        defer { store.stop() }

        let deadline = Date().addingTimeInterval(3)
        while !store.snapshot.hasProbedSourceAvailability && Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }

        #expect(store.snapshot.hasProbedSourceAvailability == true)
    }

    @Test("AppUpdateController caches eligibility across scheduled ticks and revalidates after download and before install")
    @MainActor
    func updaterEligibilityCachingAndRevalidation() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("quota-updater-ctrl-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let suiteName = "quota-updater-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let runningBundleURL = root.appendingPathComponent("Apps/Quota.app", isDirectory: true)
        try createMinimalAppBundle(at: runningBundleURL, version: "1.1.0")
        let runningBundle = try #require(Bundle(url: runningBundleURL))

        let stagedSourceBundle = root.appendingPathComponent("Source/Quota.app", isDirectory: true)
        try createMinimalAppBundle(at: stagedSourceBundle, version: "1.2.0")

        let downloadDir = root.appendingPathComponent("Download", isDirectory: true)
        try fm.createDirectory(at: downloadDir, withIntermediateDirectories: true)
        let dmgURL = downloadDir.appendingPathComponent("Quota-1.2.0.dmg", isDirectory: false)
        try Data("synthetic-dmg".utf8).write(to: dmgURL)
        let digest = try SHA256DigestHelper.sha256Hex(ofFileAt: dmgURL)

        let release = RemoteRelease(
            version: try #require(AppVersion(string: "1.2.0")),
            tagName: "v1.2.0",
            dmgAssetName: "Quota-1.2.0.dmg",
            sha256AssetName: "Quota-1.2.0.dmg.sha256",
            dmgURL: try #require(URL(string: "https://github.com/yuhanwang14/Quota/releases/download/v1.2.0/Quota-1.2.0.dmg")),
            sha256URL: try #require(URL(string: "https://github.com/yuhanwang14/Quota/releases/download/v1.2.0/Quota-1.2.0.dmg.sha256"))
        )

        let counter = EligibilityCheckState()
        let relaunchRecorder = BoolFlagRecorder()
        let terminateRecorder = BoolFlagRecorder()
        let clock = ControlledClock(now: Date(timeIntervalSince1970: 1_800_000_000))

        let network = StubUpdateNetworkClient(
            release: release,
            staged: StagedUpdateDownload(
                release: release,
                directoryURL: downloadDir,
                dmgURL: dmgURL,
                expectedSHA256: digest
            )
        )
        let installer = UpdateInstaller(
            runInvocation: { invocation in
                if case .hdiutilAttach(let mountPoint, _) = invocation {
                    let mountedApp = URL(fileURLWithPath: mountPoint).appendingPathComponent("Quota.app", isDirectory: true)
                    try FileManager.default.copyItem(at: stagedSourceBundle, to: mountedApp)
                }
                return ProcessOutput(exitCode: 0, stdout: Data(), stderr: Data(), durationMs: 1)
            },
            verifySignature: { _ in true },
            eligibilityProvider: { .eligible }
        )

        let controller = AppUpdateController(
            defaults: defaults,
            networkClient: network,
            installer: installer,
            eligibilityProvider: { counter.recordAndReturn() },
            nowProvider: { clock.current },
            bundleProvider: { runningBundle },
            relaunchHandler: { _ in relaunchRecorder.mark() },
            terminateHandler: { terminateRecorder.mark() },
            automaticallyChecksProvider: { true },
            automaticallyInstallsProvider: { true },
            isPanelVisibleProvider: { false },
            isDetailWindowVisibleProvider: { false }
        )

        #expect(counter.count == 1)
        #expect(controller.eligibility == .eligible)

        for _ in 0..<5 {
            await controller.evaluateScheduledTick()
        }
        #expect(counter.count == 1)

        clock.advance(by: UpdateSchedulePolicy.initialCheckDelaySeconds + 1)
        await controller.evaluateScheduledTick()

        #expect(counter.count == 3)
        #expect(relaunchRecorder.triggered == true)
        #expect(terminateRecorder.triggered == true)
    }

    @Test("AppUpdateController drops staged download when post-download eligibility check fails")
    @MainActor
    func updaterDropsDownloadWhenEligibilityChanges() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("quota-updater-ineligible-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let suiteName = "quota-updater-ineligible-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let runningBundleURL = root.appendingPathComponent("Apps/Quota.app", isDirectory: true)
        try createMinimalAppBundle(at: runningBundleURL, version: "1.1.0")
        let runningBundle = try #require(Bundle(url: runningBundleURL))

        let downloadDir = root.appendingPathComponent("Download", isDirectory: true)
        try fm.createDirectory(at: downloadDir, withIntermediateDirectories: true)
        let dmgURL = downloadDir.appendingPathComponent("Quota-1.2.0.dmg", isDirectory: false)
        try Data("synthetic-dmg".utf8).write(to: dmgURL)
        let digest = try SHA256DigestHelper.sha256Hex(ofFileAt: dmgURL)

        let release = RemoteRelease(
            version: try #require(AppVersion(string: "1.2.0")),
            tagName: "v1.2.0",
            dmgAssetName: "Quota-1.2.0.dmg",
            sha256AssetName: "Quota-1.2.0.dmg.sha256",
            dmgURL: try #require(URL(string: "https://github.com/yuhanwang14/Quota/releases/download/v1.2.0/Quota-1.2.0.dmg")),
            sha256URL: try #require(URL(string: "https://github.com/yuhanwang14/Quota/releases/download/v1.2.0/Quota-1.2.0.dmg.sha256"))
        )

        let counter = EligibilityCheckState(results: [.eligible, .localBuild])
        let clock = ControlledClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let network = StubUpdateNetworkClient(
            release: release,
            staged: StagedUpdateDownload(
                release: release,
                directoryURL: downloadDir,
                dmgURL: dmgURL,
                expectedSHA256: digest
            )
        )

        let controller = AppUpdateController(
            defaults: defaults,
            networkClient: network,
            installer: UpdateInstaller(
                runInvocation: { _ in Issue.record("Install should not run when post-download eligibility fails"); return ProcessOutput(exitCode: 1, stdout: Data(), stderr: Data(), durationMs: 1) },
                verifySignature: { _ in true },
                eligibilityProvider: { .eligible }
            ),
            eligibilityProvider: { counter.recordAndReturn() },
            nowProvider: { clock.current },
            bundleProvider: { runningBundle },
            relaunchHandler: { _ in Issue.record("Relaunch should not run") },
            terminateHandler: { Issue.record("Terminate should not run") },
            automaticallyChecksProvider: { true },
            automaticallyInstallsProvider: { true },
            isPanelVisibleProvider: { false },
            isDetailWindowVisibleProvider: { false }
        )

        clock.advance(by: UpdateSchedulePolicy.initialCheckDelaySeconds + 1)
        await controller.evaluateScheduledTick()

        #expect(counter.count == 2)
        #expect(controller.eligibility == .localBuild)
        #expect(controller.status == .available(release.version))
        #expect(!fm.fileExists(atPath: downloadDir.path))
    }

    private func createMinimalAppBundle(at bundleURL: URL, version: String) throws {
        let fm = FileManager.default
        let contents = bundleURL.appendingPathComponent("Contents", isDirectory: true)
        try fm.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "CFBundleIdentifier": "com.yuhanwang.quota",
            "CFBundleShortVersionString": version,
            "CFBundleVersion": version
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: contents.appendingPathComponent("Info.plist"))
    }
}

private struct StartupStubOcxClient: OcxDataClient {
    func fetchAccounts(refresh: Bool) async throws -> [QuotaAccount] {
        throw SourceError.daemonOffline(tool: "ocx")
    }

    func fetchUsage(range: UsageRange, surface: UsageSurface) async throws -> UsageReport {
        throw SourceError.daemonOffline(tool: "ocx")
    }
}

private struct StartupStubAgyClient: AgyDataClient {
    func fetchAccounts() async throws -> [QuotaAccount] {
        throw SourceError.daemonOffline(tool: "agy")
    }

    func fetchAccounts(for extraAccount: AgyExtraAccount) async throws -> [QuotaAccount] {
        throw SourceError.daemonOffline(tool: "agy")
    }
}

private struct StubUpdateNetworkClient: UpdateNetworking {
    let release: RemoteRelease
    let staged: StagedUpdateDownload

    func fetchLatestRelease(currentVersion: String) async throws -> UpdateFeedFetchResult {
        .release(release)
    }

    func downloadAndVerifyDMG(for release: RemoteRelease, currentVersion: String) async throws -> StagedUpdateDownload {
        staged
    }
}

private final class EligibilityCheckState: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: (count: 0, results: [UpdateInstallEligibility]()))

    init(results: [UpdateInstallEligibility] = [.eligible]) {
        self.lock.withLock { state in
            state.results = results
        }
    }

    var count: Int {
        lock.withLock { $0.count }
    }

    func recordAndReturn() -> UpdateInstallEligibility {
        lock.withLock { state in
            let index = state.count
            state.count += 1
            if index < state.results.count {
                return state.results[index]
            }
            return state.results.last ?? .eligible
        }
    }
}

private final class ControlledClock: @unchecked Sendable {
    private let lock: OSAllocatedUnfairLock<Date>

    init(now: Date) {
        self.lock = OSAllocatedUnfairLock(initialState: now)
    }

    var current: Date {
        lock.withLock { $0 }
    }

    func advance(by seconds: TimeInterval) {
        lock.withLock { $0 = $0.addingTimeInterval(seconds) }
    }
}

private final class BoolFlagRecorder: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: false)

    var triggered: Bool {
        lock.withLock { $0 }
    }

    func mark() {
        lock.withLock { $0 = true }
    }
}
