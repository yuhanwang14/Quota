import Foundation
import Testing
@testable import Quota
@testable import QuotaCore

@Suite("Foreground usage refresh")
@MainActor
struct ForegroundRangeTests {
    @Test("Opening and refocusing detail publishes both selections while all-time history is suspended")
    func openDetail() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let detail = DetailDiagnosticsCoordinator(coordinator: fixture.coordinator)
        detail.detailOverviewRange = .today
        detail.detailOcxRange = .sevenDays
        detail.detailOcxSurface = .codex
        let opening = detail.onDetailWindowOpened()
        let ready = await eventually {
            let snapshot = await fixture.coordinator.currentSnapshot()
            return snapshot.ocxUsageAll.isRefreshing && snapshot.ocxUsageToday.value != nil
                && snapshot.usageState(for: .sevenDays, surface: .codex).value != nil
        }
        let refocused = detail.onDetailWindowOpened()
        await fixture.client.releaseHistory()
        await opening?.value
        await refocused?.value
        #expect(ready)
        #expect(detail.detailWindowGeneration == 1)
        let queries = await fixture.client.queries
        #expect(queries.count == 3)
        #expect(detail.diagnosticsSnapshot != nil)
        await detail.onDetailWindowClosed().value
    }

    @Test("Closing during an all-time read skips diagnostics and keeps one shared history request")
    func closeDuringHistory() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let detail = DetailDiagnosticsCoordinator(coordinator: fixture.coordinator)
        let opening = detail.onDetailWindowOpened()
        let started = await eventually { await fixture.coordinator.currentSnapshot().ocxUsageAll.isRefreshing }
        await detail.onDetailWindowClosed().value
        await fixture.client.releaseHistory()
        await opening?.value
        #expect(started)
        #expect(detail.diagnosticsSnapshot == nil)
        #expect(detail.lastToolDiscoveryAt == nil)
        let queries = await fixture.client.queries
        #expect(queries == [UsageQueryKey(range: .all, surface: .all)])
    }

    @Test("Manual refresh publishes the overview before all-time history finishes")
    func manualRefresh() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        fixture.store.detailOverviewRange = .thirtyDays
        fixture.store.refreshAllHistorySources()
        let ready = await eventually {
            let snapshot = await fixture.coordinator.currentSnapshot()
            return snapshot.ocxUsageAll.isRefreshing && snapshot.ocxUsage30d.value != nil
        }
        await fixture.client.releaseHistory()
        let finished = await eventually { await fixture.coordinator.currentSnapshot().ocxUsageAll.value != nil }
        #expect(ready)
        #expect(finished)
        let queries = await fixture.client.queries
        #expect(queries.count == 2)
    }

    @Test("The token menu rebuilds Today after travel even with the panel closed")
    func menuAfterTravel() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let store = fixture.store
        let oldIdentifier = store.currentTimeZoneIdentifier == "Asia/Tokyo" ? "Asia/Shanghai" : "Asia/Tokyo"
        let oldZone = try #require(TimeZone(identifier: oldIdentifier))
        store.currentTimeZoneIdentifier = oldZone.identifier
        let previous = try OcxUsageMapper.map(
            jsonData: Data(#"{"summary":{"requests":1,"totalTokens":7}}"#.utf8), timeZone: oldZone
        )
        store.snapshot = CoordinatorSnapshot(ocxUsageToday: SourceFetchState(value: previous))
        fixture.clients.onChange()
        let initial = await eventually { store.menuBarContent().todayTokens == 7 }
        #expect(initial)
        store.handleSystemTimeZoneDidChange()
        #expect(store.menuBarContent().todayTokens == nil)
        let refreshed = await eventually { await fixture.coordinator.currentSnapshot().ocxUsageToday.value != nil }
        #expect(refreshed)
        store.snapshot = await fixture.coordinator.currentSnapshot()
        fixture.clients.onChange()
        let rebuilt = await eventually { store.menuBarContent().todayTokens == 42 }
        #expect(rebuilt)
        #expect(!store.isPanelVisible)
        let queries = await fixture.client.queries
        #expect(queries == [UsageQueryKey(range: .today, surface: .all)])
    }

    private func eventually(_ condition: @MainActor () async -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(3)
        while ContinuousClock.now < deadline {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }
}

@MainActor
private struct Fixture {
    let home: URL
    let defaults: UserDefaults
    let client = ForegroundClient()
    let clients = ClientHistoryController { zone, _ in ClientUsageHistory(timeZone: zone) }
    let coordinator: RefreshCoordinator
    let store: AppStore

    init() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        home = root
        defaults = try #require(UserDefaults(suiteName: root.lastPathComponent))
        let preferences = UserPreferences(
            menuBarMode: .logoAndTokens, automaticallyChecksForUpdates: false,
            disabledSources: Set(DataSourceKind.allCases).subtracting([.ocx]), companionSyncEnabled: false
        )
        let preferencesStore = PreferencesStore(suiteName: root.lastPathComponent)
        preferencesStore.save(preferences)
        let cache = SnapshotCacheStore(fileURL: root.appendingPathComponent("snapshot.json"))
        let locator = ToolLocator(
            homeDirectory: root.path, extraBinDirectories: [], zstdDirectories: [], shellFallbackRunner: { _ in nil }
        )
        coordinator = RefreshCoordinator(
            preferences: preferences, commandRunner: CommandRunner(locator: locator), ocxClient: client, agyClient: client,
            codexReader: CodexHistoryReader(homeDirectory: root.path),
            claudeReader: ClaudeHistoryReader(homeDirectory: root.path),
            agyHistoryReader: AgyHistoryReader(homeDirectory: root.path),
            agyTokenReader: AgyTokenHistoryReader(homeDirectory: root.path),
            agyAccountDiscovery: AgyAccountDiscovery(homeDirectory: root.path),
            cursorReader: CursorHistoryReader(homeDirectory: root.path),
            cacheStore: cache
        )
        store = AppStore(
            preferencesStore: preferencesStore, cacheStore: cache, defaults: defaults, coordinator: coordinator,
            localController: LocalModelController(readLog: { _ in nil }), clientController: clients
        )
    }

    func cleanUp() {
        defaults.removePersistentDomain(forName: home.lastPathComponent)
        try? FileManager.default.removeItem(at: home)
    }
}

private actor ForegroundClient: OcxDataClient, AgyDataClient {
    private(set) var queries: [UsageQueryKey] = []
    private let gate = AsyncStream<Void>.makeStream()

    func releaseHistory() { gate.continuation.finish() }
    func fetchAccounts(refresh: Bool) async throws -> [QuotaAccount] { [] }
    func fetchAccounts() async throws -> [QuotaAccount] { [] }
    func fetchAccounts(for extraAccount: AgyExtraAccount) async throws -> [QuotaAccount] { [] }

    func fetchUsage(range: UsageRange, surface: UsageSurface) async throws -> UsageReport {
        queries.append(UsageQueryKey(range: range, surface: surface))
        if range == .all {
            var iterator = gate.stream.makeAsyncIterator()
            _ = await iterator.next()
        }
        return try OcxUsageMapper.map(
            jsonData: Data(#"{"summary":{"requests":1,"totalTokens":42}}"#.utf8),
            expectedRange: range, expectedSurface: surface
        )
    }
}
