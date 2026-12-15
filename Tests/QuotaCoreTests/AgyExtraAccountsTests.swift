import Foundation
import Testing
@testable import QuotaCore

@Suite("Extra agy accounts")
struct AgyExtraAccountsTests {
    private static let primaryIDs = ["agy:Gemini Models", "agy:Claude and GPT models"]

    private func createTempHome() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("quota-agy-accounts-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func createAccount(_ name: String, in home: URL, withAntigravityDirectory: Bool = true) throws {
        let accountHome = home.appendingPathComponent(".agy-accounts/accounts/\(name)/home")
        let leaf = withAntigravityDirectory ? accountHome.appendingPathComponent(".gemini/antigravity-cli") : accountHome.appendingPathComponent(".gemini")
        try FileManager.default.createDirectory(at: leaf, withIntermediateDirectories: true)
    }

    private func makeCoordinator(home: URL, client: ExtraAccountsMockAgyClient) -> (RefreshCoordinator, SnapshotCacheStore) {
        let cacheStore = SnapshotCacheStore(fileURL: home.appendingPathComponent("snapshot.json"))
        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: OfflineOcxClient(),
            agyClient: client,
            codexReader: CodexHistoryReader(databasePath: home.appendingPathComponent("missing-state.sqlite").path),
            claudeReader: ClaudeHistoryReader(filePath: home.appendingPathComponent("missing-stats.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: home.appendingPathComponent("missing-summaries.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: []),
            agyAccountDiscovery: AgyAccountDiscovery(homeDirectory: home.path),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: home.appendingPathComponent("missing-state.vscdb").path,
                aiTrackingDbPath: home.appendingPathComponent("missing-tracking.db").path
            ),
            cacheStore: cacheStore
        )
        return (coordinator, cacheStore)
    }

    @Test("Account names follow the launcher pattern and main stays reserved for the primary")
    func accountNameValidation() {
        for valid in ["work", "w", "0abc", "a1_b-c", String(repeating: "x", count: 32)] {
            #expect(AgyAccountDiscovery.isValidAccountName(valid), "\(valid)")
        }
        for invalid in ["", "main", "Work", "-work", "_work", "work.old", "work space", "a/b", String(repeating: "x", count: 33)] {
            #expect(!AgyAccountDiscovery.isValidAccountName(invalid), "\(invalid)")
        }
    }

    @Test("Discovery keeps valid names whose home contains antigravity-cli, sorted by name")
    func discoveryFiltersAccounts() throws {
        let home = try createTempHome()
        defer { try? FileManager.default.removeItem(at: home) }

        #expect(AgyAccountDiscovery(homeDirectory: home.path).extraAccounts().isEmpty)

        let longest = String(repeating: "y", count: 32)
        for name in ["work", "a1_b-c", longest, "main", "Personal", "-dash", "dot.name", String(repeating: "z", count: 33)] {
            try createAccount(name, in: home)
        }
        try createAccount("no-cli", in: home, withAntigravityDirectory: false)
        let accountsDir = home.appendingPathComponent(".agy-accounts/accounts")
        try FileManager.default.createDirectory(at: accountsDir.appendingPathComponent("no-home"), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: accountsDir.appendingPathComponent("stray-file"))

        let accounts = AgyAccountDiscovery(homeDirectory: home.path).extraAccounts()
        #expect(accounts.map(\.name) == ["a1_b-c", "work", longest])
        let work = try #require(accounts.first { $0.name == "work" })
        #expect(work.homeDirectory == accountsDir.appendingPathComponent("work/home").path)
        #expect(work.label == "agy · work")
        #expect(work.summaryDatabasePath == accountsDir.appendingPathComponent("work/home/.gemini/antigravity-cli/conversation_summaries.db").path)
        #expect(work.conversationsDirectory == accountsDir.appendingPathComponent("work/home/.gemini/antigravity-cli/conversations").path)
    }

    @Test("Discovery skips an account when any directory from accounts to antigravity-cli is a symbolic link")
    func discoverySkipsSymlinkedDirectories() throws {
        let symlinkedLevels = [
            "accounts",
            "accounts/alias",
            "accounts/alias/home",
            "accounts/alias/home/.gemini",
            "accounts/alias/home/.gemini/antigravity-cli"
        ]
        for level in symlinkedLevels {
            let root = try createTempHome()
            defer { try? FileManager.default.removeItem(at: root) }
            let realHome = root.appendingPathComponent("real")
            try createAccount("alias", in: realHome)
            #expect(AgyAccountDiscovery(homeDirectory: realHome.path).extraAccounts().map(\.name) == ["alias"])

            let aliasedHome = root.appendingPathComponent("aliased")
            let link = aliasedHome.appendingPathComponent(".agy-accounts/\(level)")
            try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(
                at: link,
                withDestinationURL: realHome.appendingPathComponent(".agy-accounts/\(level)")
            )
            #expect(AgyAccountDiscovery(homeDirectory: aliasedHome.path).extraAccounts().isEmpty, "\(level)")
        }
    }

    @Test("Extra account quota runs agy usage --json with HOME and file token storage added to the usual environment")
    func extraAccountInvocation() {
        let account = AgyExtraAccount(name: "work", homeDirectory: "/tmp/quota-test/.agy-accounts/accounts/work/home")
        let invocation = WhitelistedInvocation.agyAccountUsage(account)
        #expect(invocation.tool == .agy)
        #expect(invocation.arguments == ["usage", "--json"])
        #expect(invocation.timeoutSeconds == WhitelistedInvocation.agyUsage.timeoutSeconds)
        #expect(invocation.environmentOverrides == [
            "HOME": account.homeDirectory,
            "AGY_CLI_FORCE_FILE_TOKEN_STORAGE": "1"
        ])

        let executable = "/opt/homebrew/bin/agy"
        let usualEnvironment = CommandRunner.buildEnvironment(forExecutablePath: executable)
        var expected = usualEnvironment
        expected["HOME"] = account.homeDirectory
        expected["AGY_CLI_FORCE_FILE_TOKEN_STORAGE"] = "1"
        #expect(CommandRunner.buildEnvironment(forExecutablePath: executable, invocation: invocation) == expected)
        #expect(CommandRunner.buildEnvironment(forExecutablePath: executable, invocation: .agyUsage) == usualEnvironment)
        #expect(WhitelistedInvocation.agyUsage.environmentOverrides.isEmpty)
        #expect(WhitelistedInvocation.ocxAccountList(refresh: true).environmentOverrides.isEmpty)
    }

    @Test("Extra accounts get their own ids and fallback name while primary ids stay unchanged")
    func perAccountIDs() throws {
        let data = try FixtureLoader.loadData("agy-usage.json")
        let primary = try AgyQuotaMapper.map(jsonData: data)
        #expect(primary.map(\.id) == Self.primaryIDs)
        #expect(primary.allSatisfy { $0.displayName == "agy" })
        #expect(primary.map(\.poolKind) == [.gemini, .claudeAndGPT])
        #expect(primary.map { $0.localizedDisambiguator(locale: Locale(identifier: "zh-Hans")) } == ["Gemini", "Claude 与 GPT"])
        #expect(primary.map { $0.localizedDisambiguator(locale: Locale(identifier: "en")) } == ["Gemini", "Claude & GPT"])

        let work = try AgyQuotaMapper.map(jsonData: data, extraAccount: AgyExtraAccount(name: "work", homeDirectory: "/tmp/w"))
        let personal = try AgyQuotaMapper.map(jsonData: data, extraAccount: AgyExtraAccount(name: "personal", homeDirectory: "/tmp/p"))
        #expect(work.map(\.id) == ["agy-work:Gemini Models", "agy-work:Claude and GPT models"])
        #expect(personal.map(\.id) == ["agy-personal:Gemini Models", "agy-personal:Claude and GPT models"])
        #expect(work.allSatisfy { $0.displayName == "work" })
        #expect(work.map(\.disambiguator) == primary.map(\.disambiguator))
        #expect(work.map(\.poolKind) == primary.map(\.poolKind))
        #expect(work.map(\.primaryWindows) == primary.map(\.primaryWindows))
        #expect(Set(primary.map(\.id) + work.map(\.id) + personal.map(\.id)).count == 6)
    }

    @Test("Stars and plan multipliers pool every agy Gemini pool in the Antigravity group")
    func starredPoolsAcrossAccounts() throws {
        let data = try FixtureLoader.loadData("agy-usage.json")
        let primary = try AgyQuotaMapper.map(jsonData: data)
        let workGemini = QuotaAccount(
            id: "agy-work:Gemini Models",
            source: .agy,
            provider: .antigravity,
            accountKind: .modelGroup,
            displayName: "work",
            disambiguator: "Gemini",
            isActive: true,
            health: .healthy,
            primaryWindows: [
                QuotaWindow(id: "short-0", label: "5h", kind: .fiveHour, metric: .utilization(usedFraction: 0.35)),
                QuotaWindow(id: "weekly-0", label: "周", kind: .weekly, metric: .utilization(usedFraction: 0.75))
            ]
        )
        let snapshot = CoordinatorSnapshot(
            agyAccounts: SourceFetchState(value: primary, fetchedAt: Date()),
            agyExtraAccounts: [
                "work": SourceFetchState(value: [workGemini], fetchedAt: Date()),
                "broken": SourceFetchState(lastError: .nonZeroExit(code: 1, summary: "Please sign in"))
            ]
        )
        #expect(snapshot.allQuotaAccounts.map(\.id) == Self.primaryIDs + ["agy-work:Gemini Models"])

        let defaultFocus = snapshot.focusStatus(preferences: UserPreferences())
        #expect(defaultFocus.resolvedPinnedIDs == ["agy:Gemini Models", "agy-work:Gemini Models"])
        #expect(defaultFocus.agyTrack.isOffline == false)

        var preferences = UserPreferences()
        preferences.hasCustomizedPins = true
        preferences.pinnedAccountIDs = ["agy:Gemini Models", "agy-work:Gemini Models"]
        preferences.capacityMultiplierOverrides = ["agy-work:Gemini Models": 3]
        let focus = snapshot.focusStatus(preferences: preferences)
        #expect(focus.resolvedPinnedIDs == preferences.pinnedAccountIDs)

        let fractions = FocusAggregator.capacityWeightedRemainingFractionByGroup(
            accounts: snapshot.allQuotaAccounts,
            focusedIDs: focus.resolvedPinnedIDs,
            capacityMultiplier: { preferences.capacityMultiplierOverrides[$0.id] ?? PlanCapacity.automaticMultiplier(for: $0) }
        )
        let antigravity = try #require(fractions[.antigravity])
        #expect(abs(antigravity - 0.375) < 1e-9)
    }

    @Test("A failing extra account keeps its own error state while the primary and other accounts refresh")
    func failingExtraAccountIsIsolated() async throws {
        let home = try createTempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try createAccount("broken", in: home)
        try createAccount("work", in: home)

        let client = ExtraAccountsMockAgyClient(failingAccountNames: ["broken"])
        let (coordinator, cacheStore) = makeCoordinator(home: home, client: client)

        await coordinator.refreshAgyAccounts()
        let snapshot = await coordinator.currentSnapshot()
        #expect(snapshot.agyAccounts.value?.map(\.id) == Self.primaryIDs)
        #expect(snapshot.agyAccounts.lastError == nil)
        #expect(snapshot.agyExtraAccounts["work"]?.value?.map(\.id) == ["agy-work:Gemini Models", "agy-work:Claude and GPT models"])
        #expect(snapshot.agyExtraAccounts["work"]?.lastError == nil)
        #expect(snapshot.agyExtraAccounts["broken"]?.value == nil)
        #expect(snapshot.agyExtraAccounts["broken"]?.lastError == .nonZeroExit(code: 1, summary: "Please sign in"))
        #expect(snapshot.agyQuotaStates.allSatisfy { !$0.isRefreshing })
        #expect(snapshot.mergedAgyAccounts.value?.count == 4)
        #expect(snapshot.mergedAgyAccounts.lastError == nil)
        #expect(await coordinator.retryInfo(for: .agyAccounts).consecutiveFailures == 0)
        #expect(await client.requestedAccountNames.sorted() == ["broken", "work"])

        let cached = try #require(cacheStore.load())
        #expect(cached.agyExtraAccounts["work"]?.value?.count == 2)
        #expect(cached.agyExtraAccounts["broken"]?.lastError != nil)
        let restored = CoordinatorSnapshot.makeSnapshot(from: cached, preferences: UserPreferences())
        #expect(restored.agyExtraAccounts["work"]?.value == snapshot.agyExtraAccounts["work"]?.value)

        await client.setPrimaryFails(true)
        await coordinator.refreshAgyAccounts()
        let primaryFailed = await coordinator.currentSnapshot()
        #expect(primaryFailed.agyAccounts.lastError == .nonZeroExit(code: 1, summary: "Please sign in"))
        #expect(primaryFailed.agyAccounts.value?.map(\.id) == Self.primaryIDs)
        #expect(primaryFailed.agyExtraAccounts["work"]?.lastError == nil)
        #expect(await coordinator.retryInfo(for: .agyAccounts).consecutiveFailures == 0)

        try FileManager.default.removeItem(at: home.appendingPathComponent(".agy-accounts/accounts/broken"))
        await client.setPrimaryFails(false)
        await coordinator.refreshAgyAccounts()
        #expect(await coordinator.currentSnapshot().agyExtraAccounts.keys.sorted() == ["work"])
    }

    @Test("Account queries run concurrently up to the cap")
    func accountQueriesAreCapped() async throws {
        let home = try createTempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        for name in ["a", "b", "c", "d", "e", "f"] {
            try createAccount(name, in: home)
        }

        let client = ExtraAccountsMockAgyClient(failingAccountNames: [])
        let (coordinator, _) = makeCoordinator(home: home, client: client)
        await coordinator.refreshAgyAccounts()

        let maxConcurrent = await client.maxConcurrentRequests
        #expect(maxConcurrent > 1)
        #expect(maxConcurrent <= RefreshCoordinator.maxConcurrentAgyQuotaQueries)
        #expect(await coordinator.currentSnapshot().agyExtraAccounts.count == 6)
    }
}

private actor ExtraAccountsMockAgyClient: AgyDataClient {
    private(set) var requestedAccountNames: [String] = []
    private(set) var maxConcurrentRequests = 0
    private var concurrentRequests = 0
    private var primaryFails = false
    private let failingAccountNames: Set<String>

    init(failingAccountNames: Set<String>) {
        self.failingAccountNames = failingAccountNames
    }

    func setPrimaryFails(_ fails: Bool) {
        primaryFails = fails
    }

    func fetchAccounts() async throws -> [QuotaAccount] {
        try await respond(failing: primaryFails, extraAccount: nil)
    }

    func fetchAccounts(for extraAccount: AgyExtraAccount) async throws -> [QuotaAccount] {
        requestedAccountNames.append(extraAccount.name)
        return try await respond(failing: failingAccountNames.contains(extraAccount.name), extraAccount: extraAccount)
    }

    private func respond(failing: Bool, extraAccount: AgyExtraAccount?) async throws -> [QuotaAccount] {
        concurrentRequests += 1
        maxConcurrentRequests = max(maxConcurrentRequests, concurrentRequests)
        try? await Task.sleep(for: .milliseconds(30))
        concurrentRequests -= 1
        if failing {
            throw SourceError.nonZeroExit(code: 1, summary: "Please sign in")
        }
        return try AgyQuotaMapper.map(jsonData: FixtureLoader.loadData("agy-usage.json"), extraAccount: extraAccount)
    }
}

private struct OfflineOcxClient: OcxDataClient {
    func fetchAccounts(refresh: Bool) async throws -> [QuotaAccount] {
        throw SourceError.daemonOffline(tool: "ocx")
    }

    func fetchUsage(range: UsageRange, surface: UsageSurface) async throws -> UsageReport {
        throw SourceError.daemonOffline(tool: "ocx")
    }
}
