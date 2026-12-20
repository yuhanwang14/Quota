import Foundation
import Testing
@testable import QuotaCore

@Suite("Snapshot cache generations")
struct SnapshotCacheGenerationTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var url: URL { root.appendingPathComponent("snapshot.json") }
    private var store: SnapshotCacheStore { SnapshotCacheStore(fileURL: url) }

    private func snapshot(
        model: String = "synthetic-rollout",
        count: Int = 1,
        savedAt: Date? = nil,
        schema: Int = AppSnapshotCache.currentSchemaVersion
    ) -> AppSnapshotCache {
        let event = CodexRolloutEvent(
            timestamp: now.timeIntervalSince1970,
            model: model,
            nonCachedInputTokens: 100,
            cachedInputTokens: 0,
            cacheWriteTokens: 0,
            outputTokens: 50,
            reasoningOutputTokens: 0
        )
        let summary = CodexRolloutHistorySummary(
            cutoffDate: nil,
            totals: CodexRolloutTotals(requests: count, nonCachedInputTokens: 100 * Int64(count), outputTokens: 50 * Int64(count)),
            span: nil,
            threadCount: 1,
            mainThreadCount: 1,
            subagentThreadCount: 0,
            straddlingThreadCount: 0,
            resolvedFileCount: 1,
            models: [],
            dailyByDate: [],
            events: Array(repeating: event, count: count)
        )
        return AppSnapshotCache(
            schemaVersion: schema,
            savedAt: savedAt ?? now,
            ocxAccounts: SourceFetchState(value: [], fetchedAt: now),
            agyAccounts: SourceFetchState(),
            ocxUsageToday: SourceFetchState(fetchedAt: now),
            codexTokenHistory: SourceFetchState(value: summary, fetchedAt: now),
            historyFileStamps: ["codexTokenHistory": HistoryFileStamp(path: "/Users/example/rollout", modificationDate: now)],
            codexRolloutTimeZoneIdentifier: TimeZone.current.identifier
        )
    }

    private func coordinator(_ cache: SnapshotCacheStore, preferences: UserPreferences = UserPreferences()) -> RefreshCoordinator {
        let client = QuotaClient()
        let locator = ToolLocator(homeDirectory: root.path, extraBinDirectories: [], zstdDirectories: [])
        return RefreshCoordinator(
            preferences: preferences,
            commandRunner: CommandRunner(locator: locator),
            ocxClient: client,
            agyClient: client,
            codexReader: CodexHistoryReader(homeDirectory: root.path),
            codexRolloutReader: CodexRolloutReader(homeDirectory: root.path, toolLocator: locator),
            claudeReader: ClaudeHistoryReader(homeDirectory: root.path),
            agyHistoryReader: AgyHistoryReader(homeDirectory: root.path),
            agyTokenReader: AgyTokenHistoryReader(homeDirectory: root.path),
            agyAccountDiscovery: AgyAccountDiscovery(homeDirectory: root.path),
            cursorReader: CursorHistoryReader(homeDirectory: root.path),
            cacheStore: cache,
            nowProvider: { [now] in now }
        )
    }

    private func historyURL() throws -> URL {
        struct Reference: Decodable {
            let historyGeneration: UUID
        }
        let reference = try JSONDecoder().decode(Reference.self, from: Data(contentsOf: url))
        return url.appendingPathExtension("history-\(reference.historyGeneration.uuidString).json")
    }

    private func inode(_ file: URL) throws -> UInt64 {
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        return try #require(attributes[.systemFileNumber] as? NSNumber).uint64Value
    }

    @Test("Four quota polls after restart write only small manifests for 10,000 unchanged events")
    func quotaPollsReuseHistory() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let writer = store
        try writer.save(snapshot(count: 10_000))
        #expect(writer.historyEncodeCount == 1)
        let history = try historyURL()
        let originalID = try inode(history)
        let originalBytes = try Data(contentsOf: history)
        #expect(originalBytes.count > 1_000_000)

        let restarted = store
        let reader = coordinator(restarted)
        await reader.loadCachedSnapshot()
        var lastID = try inode(url)
        var writtenBytes = 0
        for _ in 0..<4 {
            await reader.refreshOcxAccounts()
            let nextID = try inode(url)
            #expect(nextID != lastID)
            lastID = nextID
            writtenBytes += try Data(contentsOf: url).count
            #expect(try historyURL() == history)
            #expect(try inode(history) == originalID)
        }
        #expect(restarted.historyEncodeCount == 0)
        #expect(writtenBytes < 16_384)
        #expect(try Data(contentsOf: history) == originalBytes)
        let recovered = try #require(store.load())
        #expect(recovered.ocxAccounts.value?.first?.priority == 4)
        #expect(recovered.codexTokenHistory.value?.events?.count == 10_000)
    }

    @Test("A new save time is coalesced, while equal versions with different events rotate history")
    func contentAndCleanup() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = store
        try cache.save(snapshot())
        let initialID = try inode(url)
        let old = try historyURL()
        try cache.save(snapshot(savedAt: now.addingTimeInterval(10)))
        #expect(try inode(url) == initialID)
        #expect(cache.historyEncodeCount == 1)

        try cache.save(snapshot(model: "different-model"))
        #expect(cache.historyEncodeCount == 2)
        #expect(try historyURL() != old)
        #expect(!FileManager.default.fileExists(atPath: old.path))
        #expect(store.load()?.codexTokenHistory.value?.events?.first?.model == "different-model")
    }

    @Test("Duplicate polls within ISO 8601 precision coalesce and the next freshness change persists")
    func quotaFreshness() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = store
        func poll(_ offset: TimeInterval) throws {
            let date = now.addingTimeInterval(offset)
            try cache.save(AppSnapshotCache(
                savedAt: date,
                ocxAccounts: SourceFetchState(value: [], fetchedAt: date),
                agyAccounts: SourceFetchState(),
                ocxUsageToday: SourceFetchState()
            ))
        }
        try poll(0)
        let initial = try inode(url)
        try poll(0.25)
        #expect(try inode(url) == initial)
        try poll(5)
        #expect(store.load()?.ocxAccounts.fetchedAt == now.addingTimeInterval(5))
        #expect(cache.historyEncodeCount == 1)
    }

    @Test("An independent writer cannot leave a previous quota manifest referencing a deleted history")
    func interleavedStores() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let first = store
        let second = store
        let single = snapshot(count: 1)
        try first.save(single)
        let initial = try historyURL()
        try second.save(snapshot(count: 2))
        #expect(!FileManager.default.fileExists(atPath: initial.path))
        #expect(store.load()?.codexTokenHistory.value?.events?.count == 2)
        try first.save(single)
        #expect(first.historyEncodeCount == 2)
        #expect(store.load()?.codexTokenHistory.value?.events?.count == 1)
    }

    @Test("A restart keeps the committed pair and discards only its unreferenced generations")
    func interruptedCommit() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = store
        let original = snapshot()
        try cache.save(original)
        let manifest = try Data(contentsOf: url)
        let old = try historyURL()
        let history = try Data(contentsOf: old)
        let other = SnapshotCacheStore(fileURL: root.appendingPathComponent("other.json"))
        try other.save(original)
        try cache.save(snapshot(model: "unpublished", savedAt: now.addingTimeInterval(30)))
        let unpublished = try historyURL()
        try history.write(to: old)
        try manifest.write(to: url, options: .atomic)
        #expect(store.load() == original)
        #expect(!FileManager.default.fileExists(atPath: unpublished.path))
        #expect(other.load() == original)
    }

    @Test("Missing, truncated and wrong-generation files never supply history to a manifest")
    func damagedHistory() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = store
        try cache.save(snapshot())
        let old = try Data(contentsOf: historyURL())
        let latest = snapshot(model: "latest")
        try cache.save(latest)
        let replacements: [Data?] = [old, Data("{".utf8), nil]
        for replacement in replacements {
            let file = try historyURL()
            try FileManager.default.removeItem(at: file)
            try replacement?.write(to: file)
            #expect(store.load() == nil)
            try cache.save(latest)
            #expect(store.load() == latest)
        }
    }

    @Test("Failed history encoding leaves the previous generation readable")
    func failedSave() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = store
        let original = snapshot()
        try cache.save(original)
        let invalid = AppSnapshotCache(
            savedAt: now,
            ocxAccounts: SourceFetchState(),
            agyAccounts: SourceFetchState(),
            ocxUsageToday: SourceFetchState(staleAfterSeconds: .infinity)
        )
        #expect(throws: EncodingError.self) { try cache.save(invalid) }
        #expect(store.load() == original)
    }

    @Test("Single-file schemas migrate before the first split save", arguments: [7, 8, AppSnapshotCache.currentSchemaVersion])
    func migrateSingleFile(_ schema: Int) throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let original = snapshot(schema: schema)
        try encoder.encode(original).write(to: url)

        let cache = store
        let migrated = try #require(cache.load())
        #expect(migrated.schemaVersion == AppSnapshotCache.currentSchemaVersion)
        #expect(migrated.ocxAccounts == original.ocxAccounts)
        if schema == AppSnapshotCache.currentSchemaVersion {
            #expect(migrated == original)
        } else {
            #expect(migrated.ocxUsageToday.fetchedAt == nil)
            #expect(migrated.codexTokenHistory.value == nil)
        }
        try cache.save(migrated)
        let history = try historyURL()
        #expect(FileManager.default.fileExists(atPath: history.path))
        #expect(store.load() == migrated)
    }

    @Test("Disabling Codex removes its history and stamps from disk immediately", arguments: [false, true])
    func disabledSourceCleanup(atLaunch: Bool) async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = store
        let original = snapshot()
        try cache.save(original)
        let obsolete = try historyURL()
        let disabled = UserPreferences(disabledSources: [.codex])
        let reader = coordinator(cache, preferences: atLaunch ? disabled : UserPreferences())
        await reader.loadCachedSnapshot()
        if !atLaunch { await reader.updatePreferences(disabled) }

        #expect(!FileManager.default.fileExists(atPath: obsolete.path))
        let recovered = try #require(store.load())
        #expect(recovered.ocxAccounts.value == original.ocxAccounts.value)
        #expect(recovered.codexTokenHistory.value == nil)
        #expect(recovered.codexRolloutTimeZoneIdentifier == nil)
        #expect(recovered.historyFileStamps.isEmpty)
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        for file in files {
            let text = String(decoding: try Data(contentsOf: file), as: UTF8.self)
            #expect(!text.contains("synthetic-rollout"))
        }
    }

    @Test("Quota and history files both redact errors and only the manifest contains extra accounts")
    func privacy() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = store
        let error = SourceError.decodeFailed(summary: "private@example.invalid /Users/example/private")
        let seed = AppSnapshotCache(
            savedAt: now,
            ocxAccounts: SourceFetchState(lastError: error),
            agyAccounts: SourceFetchState(),
            agyExtraAccounts: ["extra-pool": SourceFetchState(lastError: error)],
            ocxUsageToday: SourceFetchState(lastError: error),
            historyFileStamps: ["codexHistory": HistoryFileStamp(path: "/Users/example/private", modificationDate: now)]
        )
        try cache.save(seed)
        let manifest = String(decoding: try Data(contentsOf: url), as: UTF8.self)
        let history = String(decoding: try Data(contentsOf: historyURL()), as: UTF8.self)
        #expect(manifest.contains("extra-pool"))
        #expect(!history.contains("extra-pool"))
        for text in [manifest, history] {
            #expect(!text.contains("@"))
            #expect(!text.contains("Users"))
        }
        let recovered = try #require(store.load())
        #expect(recovered.ocxAccounts.lastError == error.sanitized())
        #expect(recovered.agyExtraAccounts["extra-pool"]?.lastError == error.sanitized())
        #expect(recovered.ocxUsageToday.lastError == error.sanitized())
    }
}

private actor QuotaClient: OcxDataClient, AgyDataClient {
    private var poll = 0

    func fetchAccounts(refresh: Bool) async throws -> [QuotaAccount] {
        poll += 1
        return [QuotaAccount(
            id: "quota-account",
            source: .ocx,
            provider: .openai,
            accountKind: .oauth,
            displayName: "Synthetic",
            isActive: true,
            priority: poll,
            primaryWindows: []
        )]
    }

    func fetchUsage(range: UsageRange, surface: UsageSurface) async throws -> UsageReport {
        throw SourceError.networkUnavailable
    }

    func fetchAccounts() async throws -> [QuotaAccount] { [] }

    func fetchAccounts(for extraAccount: AgyExtraAccount) async throws -> [QuotaAccount] { [] }
}
