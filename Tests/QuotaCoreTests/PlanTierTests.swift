import Foundation
import Testing
@testable import QuotaCore

@Suite("Plan tiers and account names")
struct PlanTierTests {
    private func createTempHome() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("quota-plan-tiers-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func plansDirectory(in home: URL) -> URL {
        home.appendingPathComponent(".agy-accounts/state/plans", isDirectory: true)
    }

    private func writePlanFile(_ data: Data, account: String, in home: URL) throws {
        let directory = plansDirectory(in: home)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent("\(account).json"))
    }

    private func planJSON(account: String, plan: String = "Google AI Pro", maskedEmail: String) -> Data {
        Data(#"{"account":"\#(account)","plan":"\#(plan)","maskedEmail":"\#(maskedEmail)","capturedAt":"2026-12-09T03:00:00Z"}"#.utf8)
    }

    private func createAgyAccount(_ name: String, in home: URL) throws {
        let antigravityDirectory = home.appendingPathComponent(".agy-accounts/accounts/\(name)/home/.gemini/antigravity-cli")
        try FileManager.default.createDirectory(at: antigravityDirectory, withIntermediateDirectories: true)
    }

    private func makeAccount(
        id: String = "ocx:test:1",
        source: DataSourceKind = .ocx,
        provider: ProviderID,
        plan: String?,
        windows: [QuotaWindow] = []
    ) -> QuotaAccount {
        QuotaAccount(
            id: id,
            source: source,
            provider: provider,
            accountKind: source == .agy ? .modelGroup : .oauth,
            displayName: "x",
            plan: plan,
            isActive: true,
            primaryWindows: windows
        )
    }

    private func makeCoordinator(home: URL) -> RefreshCoordinator {
        RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: PlanTierOfflineOcxClient(),
            agyClient: PlanTierFixtureAgyClient(),
            codexReader: CodexHistoryReader(databasePath: home.appendingPathComponent("missing-state.sqlite").path),
            claudeReader: ClaudeHistoryReader(filePath: home.appendingPathComponent("missing-stats.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: home.appendingPathComponent("missing-summaries.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: []),
            agyAccountDiscovery: AgyAccountDiscovery(homeDirectory: home.path),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: home.appendingPathComponent("missing-state.vscdb").path,
                aiTrackingDbPath: home.appendingPathComponent("missing-tracking.db").path
            ),
            cacheStore: SnapshotCacheStore(fileURL: home.appendingPathComponent("snapshot.json"))
        )
    }

    @Test("A valid main plan file is read and a plan file without a discovered account is refused")
    func readsValidPlanFile() throws {
        let home = try createTempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let discovery = AgyAccountDiscovery(homeDirectory: home.path)
        #expect(discovery.planRecord(forAccount: "main") == nil)

        try writePlanFile(FixtureLoader.loadData("agy-plan-main.json"), account: "main", in: home)
        try writePlanFile(FixtureLoader.loadData("agy-plan-work.json"), account: "work", in: home)

        let main = try #require(discovery.planRecord(forAccount: "main"))
        #expect(main.plan == "Google AI Ultra")
        #expect(main.maskedEmail == "q***z")
        #expect(discovery.extraAccounts().isEmpty)
        #expect(discovery.planRecord(forAccount: "work") == nil)
        #expect(discovery.planRecord(forAccount: "other") == nil)
        #expect(discovery.planRecord(forAccount: "../plans/main") == nil)
    }

    @Test("The plan file of an extra account is read once discovery returns that account")
    func readsPlanFileOfDiscoveredAccount() throws {
        let home = try createTempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let discovery = AgyAccountDiscovery(homeDirectory: home.path)
        try writePlanFile(FixtureLoader.loadData("agy-plan-work.json"), account: "work", in: home)
        #expect(discovery.planRecord(forAccount: "work") == nil)

        try createAgyAccount("work", in: home)
        #expect(discovery.extraAccounts().map(\.name) == ["work"])
        let work = try #require(discovery.planRecord(forAccount: "work"))
        #expect(work.plan == "Google AI Pro")
        #expect(work.maskedEmail == "w***k")
        #expect(discovery.planRecord(forAccount: "other") == nil)
    }

    @Test("Reading plan files with a pre-discovered account list reuses that list without re-enumerating")
    func reusesDiscoveredAccountsWhenReadingPlanFiles() throws {
        let home = try createTempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try createAgyAccount("work", in: home)
        try createAgyAccount("alt", in: home)
        try writePlanFile(FixtureLoader.loadData("agy-plan-main.json"), account: "main", in: home)
        try writePlanFile(FixtureLoader.loadData("agy-plan-work.json"), account: "work", in: home)
        try writePlanFile(planJSON(account: "alt", plan: "Free", maskedEmail: "a***t"), account: "alt", in: home)

        let discovery = AgyAccountDiscovery(homeDirectory: home.path)
        let discovered = discovery.extraAccounts()
        #expect(discovered.map(\.name) == ["alt", "work"])
        #expect(discovery.planRecord(forAccount: "main", discoveredAccounts: discovered)?.plan == "Google AI Ultra")
        #expect(discovery.planRecord(forAccount: "work", discoveredAccounts: discovered)?.maskedEmail == "w***k")
        #expect(discovery.planRecord(forAccount: "alt", discoveredAccounts: discovered)?.plan == "Free")
        #expect(discovery.planRecord(forAccount: "work", discoveredAccounts: []) == nil)
        #expect(discovery.planRecord(forAccount: "main", discoveredAccounts: [])?.plan == "Google AI Ultra")
    }

    @Test("A symbolic link at any level from state to the plan file is rejected")
    func rejectsSymlinkedPlanFiles() throws {
        for level in ["state", "state/plans", "state/plans/main.json"] {
            let root = try createTempHome()
            defer { try? FileManager.default.removeItem(at: root) }
            let realHome = root.appendingPathComponent("real")
            try writePlanFile(FixtureLoader.loadData("agy-plan-main.json"), account: "main", in: realHome)
            #expect(AgyAccountDiscovery(homeDirectory: realHome.path).planRecord(forAccount: "main") != nil)

            let aliasedHome = root.appendingPathComponent("aliased")
            let link = aliasedHome.appendingPathComponent(".agy-accounts/\(level)")
            try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(
                at: link,
                withDestinationURL: realHome.appendingPathComponent(".agy-accounts/\(level)")
            )
            #expect(AgyAccountDiscovery(homeDirectory: aliasedHome.path).planRecord(forAccount: "main") == nil, "\(level)")
        }
    }

    @Test("Plan files larger than 4 KB or that are not regular files are rejected")
    func rejectsOversizedPlanFiles() throws {
        let home = try createTempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let discovery = AgyAccountDiscovery(homeDirectory: home.path)
        let valid = try FixtureLoader.loadData("agy-plan-main.json")

        let atLimit = valid + Data(repeating: 0x20, count: AgyPlanRecord.maximumFileSize - valid.count)
        try writePlanFile(atLimit, account: "main", in: home)
        #expect(discovery.planRecord(forAccount: "main")?.plan == "Google AI Ultra")

        try writePlanFile(atLimit + Data([0x20]), account: "main", in: home)
        #expect(discovery.planRecord(forAccount: "main") == nil)

        try createAgyAccount("work", in: home)
        try FileManager.default.createDirectory(at: plansDirectory(in: home).appendingPathComponent("work.json"), withIntermediateDirectories: true)
        #expect(discovery.planRecord(forAccount: "work") == nil)
    }

    @Test("A masked email containing @ invalidates the whole plan file")
    func rejectsMaskedEmailWithAtSign() throws {
        let home = try createTempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try writePlanFile(planJSON(account: "main", maskedEmail: "q***z@example.com"), account: "main", in: home)
        #expect(AgyAccountDiscovery(homeDirectory: home.path).planRecord(forAccount: "main") == nil)
    }

    @Test("Plan file fields are validated strictly and passed through TextSanitizer")
    func validatesPlanFields() throws {
        for maskedEmail in ["q***z", "q***", "é***x", "7***"] {
            #expect(AgyPlanRecord(jsonData: planJSON(account: "main", maskedEmail: maskedEmail), account: "main") != nil, "\(maskedEmail)")
        }
        for maskedEmail in ["", "qz", "q**z", "q****z", "***z", "qq***z", "q***zz", "q *** z", "q***@", "@***z", "q@x***z"] {
            #expect(AgyPlanRecord(jsonData: planJSON(account: "main", maskedEmail: maskedEmail), account: "main") == nil, "\(maskedEmail)")
        }

        let longestPlan = String(repeating: "p", count: AgyPlanRecord.maximumPlanLength)
        #expect(AgyPlanRecord(jsonData: planJSON(account: "main", plan: longestPlan, maskedEmail: "q***z"), account: "main") != nil)
        #expect(AgyPlanRecord(jsonData: planJSON(account: "main", plan: longestPlan + "p", maskedEmail: "q***z"), account: "main") == nil)
        #expect(AgyPlanRecord(jsonData: planJSON(account: "main", plan: "  ", maskedEmail: "q***z"), account: "main") == nil)

        let invalidDocuments = [
            #"{"account":"main","plan":"Google AI Pro","maskedEmail":"q***z","capturedAt":"2026-12-09T03:00:00Z","token":"x"}"#,
            #"{"account":"main","plan":"Google AI Pro","maskedEmail":"q***z"}"#,
            #"{"account":"main","plan":"Google AI Pro","maskedEmail":"q***z","capturedAt":"yesterday"}"#,
            #"{"account":"main","plan":20,"maskedEmail":"q***z","capturedAt":"2026-12-09T03:00:00Z"}"#,
            #"{"account":"work","plan":"Google AI Pro","maskedEmail":"q***z","capturedAt":"2026-12-09T03:00:00Z"}"#,
            #"[{"account":"main","plan":"Google AI Pro","maskedEmail":"q***z","capturedAt":"2026-12-09T03:00:00Z"}]"#,
            "not json"
        ]
        for document in invalidDocuments {
            #expect(AgyPlanRecord(jsonData: Data(document.utf8), account: "main") == nil, "\(document)")
        }

        let sanitized = try #require(AgyPlanRecord(
            jsonData: planJSON(account: "main", plan: "Google AI Ultra a.b@example.com", maskedEmail: "q***z"),
            account: "main"
        ))
        #expect(!sanitized.plan.contains("@"))
        #expect(sanitized.plan.hasPrefix("Google AI Ultra"))
    }

    @Test("agy Gemini pools use the official plan multiplier and Claude and GPT pools stay at 1")
    func agyCapacityByPlan() throws {
        let primary = try AgyQuotaMapper.map(jsonData: FixtureLoader.loadData("agy-usage.json"))
        let extra = try AgyQuotaMapper.map(
            jsonData: FixtureLoader.loadData("agy-usage.json"),
            extraAccount: AgyExtraAccount(name: "work", homeDirectory: "/tmp/w")
        )
        let expectations: [(plan: String?, gemini: Double)] = [
            ("Google AI Ultra", 20),
            ("google ai ultra", 20),
            ("Google AI Pro", 1),
            ("Free", 1),
            ("Google AI Plus", 1),
            (nil, 1)
        ]
        for expectation in expectations {
            let named = AgyQuotaMapper.applying(AgyAccountIdentity(name: "q***z", plan: expectation.plan), to: primary + extra)
            let geminiPools = named.filter { $0.id.hasSuffix(":Gemini Models") }
            let claudePools = named.filter { $0.id.hasSuffix(":Claude and GPT models") }
            #expect(geminiPools.count == 2)
            #expect(claudePools.count == 2)
            #expect(geminiPools.allSatisfy { PlanCapacity.automaticMultiplier(for: $0) == expectation.gemini }, "\(String(describing: expectation.plan))")
            #expect(claudePools.allSatisfy { PlanCapacity.automaticMultiplier(for: $0) == 1 }, "\(String(describing: expectation.plan))")
        }

        let ocxAntigravity = makeAccount(id: "ocx:antigravity:1", provider: .antigravity, plan: "Google AI Ultra")
        #expect(PlanCapacity.automaticMultiplier(for: ocxAntigravity) == 1)
    }

    @Test("Saved multiplier overrides still win over the plan multiplier")
    func overridesStillWin() throws {
        let primary = AgyQuotaMapper.applying(
            AgyAccountIdentity(name: "q***z", plan: "Google AI Ultra"),
            to: try AgyQuotaMapper.map(jsonData: FixtureLoader.loadData("agy-usage.json"))
        )
        let ultraGemini = try #require(primary.first { $0.id == "agy:Gemini Models" })
        #expect(PlanCapacity.effectiveMultiplier(for: ultraGemini, overrides: [:]) == 20)
        #expect(PlanCapacity.effectiveMultiplier(for: ultraGemini, overrides: [ultraGemini.id: 5]) == 5)

        let claudeMax = makeAccount(provider: .anthropic, plan: "max_5x")
        #expect(PlanCapacity.effectiveMultiplier(for: claudeMax, overrides: [:]) == 5)
        #expect(PlanCapacity.effectiveMultiplier(for: claudeMax, overrides: [claudeMax.id: 1]) == 1)

        let workGemini = makeAccount(
            id: "agy-work:Gemini Models",
            source: .agy,
            provider: .antigravity,
            plan: "Google AI Pro",
            windows: [
                QuotaWindow(id: "short-0", label: "5h", kind: .fiveHour, metric: .utilization(usedFraction: 0.35)),
                QuotaWindow(id: "weekly-0", label: "周", kind: .weekly, metric: .utilization(usedFraction: 0.75))
            ]
        )
        let focused: Set<String> = [ultraGemini.id, workGemini.id]
        let automatic = FocusAggregator.capacityWeightedRemainingFractionByGroup(
            accounts: [ultraGemini, workGemini],
            focusedIDs: focused,
            capacityMultiplier: { PlanCapacity.effectiveMultiplier(for: $0, overrides: [:]) }
        )
        #expect(abs((automatic[.antigravity] ?? 0) - (0.25 * 20 + 0.65) / 21) < 1e-9)

        let overridden = FocusAggregator.capacityWeightedRemainingFractionByGroup(
            accounts: [ultraGemini, workGemini],
            focusedIDs: focused,
            capacityMultiplier: { PlanCapacity.effectiveMultiplier(for: $0, overrides: [ultraGemini.id: 5]) }
        )
        #expect(abs((overridden[.antigravity] ?? 0) - (0.25 * 5 + 0.65) / 6) < 1e-9)
    }

    @Test("ocx accounts are named by their masked email and never by custom labels")
    func ocxNamesUseMaskedEmail() throws {
        let accounts = try OcxQuotaMapper.map(jsonData: FixtureLoader.loadData("ocx-account-list-names.json"))
        #expect(accounts.count == 7)

        let byID = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
        let nativeMain = try #require(byID["ocx:openai:__main__"])
        let poolTwin = try #require(byID["ocx:openai:pool-7f3a9c1e"])
        #expect(nativeMain.displayName == "z***1")
        #expect(poolTwin.displayName == "z***1")
        #expect(nativeMain.disambiguator == "__main")
        #expect(poolTwin.disambiguator == "pool-7")

        let shortLocal = try #require(byID["ocx:openai:pool-b81d4e20"])
        #expect(shortLocal.displayName == "t***")
        #expect(shortLocal.disambiguator == nil)

        let claudeSlot1 = try #require(accounts.first { $0.provider == .anthropic })
        #expect(claudeSlot1.displayName == "c***9")
        let claudeSlot2 = try #require(accounts.first { $0.provider == .anthropic2 })
        #expect(claudeSlot2.displayName == "Claude")
        #expect(claudeSlot2.disambiguator == nil)
        let cursor = try #require(accounts.first { $0.provider == .cursor })
        #expect(cursor.displayName == "Grok Build (Cursor)")
        let deepseek = try #require(accounts.first { $0.provider == .deepseek })
        #expect(deepseek.displayName == "DeepSeek API")
        #expect(deepseek.disambiguator == nil)

        let names = accounts.map(\.displayName) + accounts.compactMap(\.disambiguator)
        for label in ["HPro", "prolite", "Team A", "WorkClaude", "Account 1"] {
            #expect(!names.contains(label), "\(label)")
        }
        let encoded = String(data: try JSONEncoder().encode(accounts), encoding: .utf8) ?? ""
        #expect(!encoded.contains("@"))
        #expect(!encoded.contains("zoe.one1"))
        #expect(!encoded.contains("zara.q1"))
    }

    @Test("Email masking keeps only the first and last character of the local part")
    func maskedEmailLocalPart() {
        #expect(TextSanitizer.maskedEmailLocalPart("alice.smith@example.com") == "a***h")
        #expect(TextSanitizer.maskedEmailLocalPart(" ab@example.com ") == "a***")
        #expect(TextSanitizer.maskedEmailLocalPart("a@example.com") == "a***")
        #expect(TextSanitizer.maskedEmailLocalPart("c***9@example.com") == "c***9")
        for notEmail in ["HPro", "prolite", "Account 1", "@example.com", "alice@", "John Doe <jd@example.com>"] {
            #expect(TextSanitizer.maskedEmailLocalPart(notEmail) == nil, "\(notEmail)")
        }
    }

    @Test("Email masking accepts every RFC 5322 dot-atom local-part character and still rejects non-emails")
    func maskedEmailLocalPartAcceptsDotAtomCharacters() {
        #expect(TextSanitizer.maskedEmailLocalPart("o'brien@example.com") == "o***n")
        #expect(TextSanitizer.maskedEmailLocalPart("!#$%&'*+/=?^_`{|}~.-@example.com") == "!***-")
        #expect(TextSanitizer.maskedEmailLocalPart("a{b}|c~d@example.com") == "a***d")
        #expect(TextSanitizer.sanitize("Signed in as o'brien@example.com") == "Signed in as o***n")
        let notEmails = [
            "o'brien",
            "o'brien@",
            "@o'brien",
            "O'Brien <ob@example.com>",
            "o brien@example.com",
            "o\"brien@example.com",
            "o,brien@example.com",
            "o(brien)@example.com",
            "o\\brien@example.com",
            "a@b@example.com"
        ]
        for notEmail in notEmails {
            #expect(TextSanitizer.maskedEmailLocalPart(notEmail) == nil, "\(notEmail)")
        }
    }

    @Test("agy accounts are named by the plan file masked email with fallbacks and disambiguation")
    func agyNamesFromPlanFiles() async throws {
        let home = try createTempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        for name in ["alt", "twin", "work"] {
            try createAgyAccount(name, in: home)
        }
        try writePlanFile(FixtureLoader.loadData("agy-plan-main.json"), account: "main", in: home)
        try writePlanFile(FixtureLoader.loadData("agy-plan-work.json"), account: "work", in: home)
        try writePlanFile(planJSON(account: "twin", maskedEmail: "w***k"), account: "twin", in: home)

        let coordinator = makeCoordinator(home: home)
        await coordinator.refreshAgyAccounts()
        let snapshot = await coordinator.currentSnapshot()

        let primary = try #require(snapshot.agyAccounts.value)
        #expect(primary.map(\.displayName) == ["q***z", "q***z"])
        #expect(primary.map(\.poolKind) == [.gemini, .claudeAndGPT])
        #expect(primary.map { $0.localizedDisambiguator(locale: Locale(identifier: "zh-Hans")) } == ["Gemini", "Claude 与 GPT"])
        #expect(primary.allSatisfy { $0.plan == "Google AI Ultra" })
        #expect(primary.compactMap { PlanBadge(account: $0)?.title } == ["Ultra", "Ultra"])
        #expect(primary.compactMap { PlanBadge(account: $0)?.level } == [.top, .top])
        #expect(snapshot.agyExtraAccounts["alt"]?.value?.map(\.displayName) == ["alt", "alt"])
        #expect(snapshot.agyExtraAccounts["alt"]?.value?.allSatisfy { $0.plan == nil } == true)
        #expect(snapshot.agyExtraAccounts["work"]?.value?.first?.displayName == "w***k · work")
        #expect(snapshot.agyExtraAccounts["twin"]?.value?.first?.displayName == "w***k · twin")
        #expect(snapshot.focusStatus(preferences: UserPreferences()).resolvedPinnedIDs == [
            "agy:Gemini Models", "agy-alt:Gemini Models", "agy-twin:Gemini Models", "agy-work:Gemini Models"
        ])

        try FileManager.default.removeItem(at: plansDirectory(in: home).appendingPathComponent("main.json"))
        try FileManager.default.removeItem(at: plansDirectory(in: home).appendingPathComponent("twin.json"))
        await coordinator.refreshAgyAccounts()
        let reread = await coordinator.currentSnapshot()
        #expect(reread.agyAccounts.value?.map(\.displayName) == ["agy", "agy"])
        #expect(reread.agyAccounts.value?.allSatisfy { $0.plan == nil } == true)
        #expect(reread.agyExtraAccounts["work"]?.value?.first?.displayName == "w***k")
        #expect(reread.agyExtraAccounts["twin"]?.value?.first?.displayName == "twin")
    }

    @Test("Identity resolution falls back to agy and the account name and qualifies duplicates")
    func identityResolution() throws {
        let records = [
            "main": try #require(AgyPlanRecord(jsonData: planJSON(account: "main", maskedEmail: "a***b"), account: "main")),
            "work": try #require(AgyPlanRecord(jsonData: planJSON(account: "work", maskedEmail: "a***b"), account: "work"))
        ]
        let identities = AgyAccountIdentity.resolve(accounts: ["main", "work", "alt"], planRecord: { records[$0] })
        #expect(identities["main"] == AgyAccountIdentity(name: "a***b · main", plan: "Google AI Pro"))
        #expect(identities["work"] == AgyAccountIdentity(name: "a***b · work", plan: "Google AI Pro"))
        #expect(identities["alt"] == AgyAccountIdentity(name: "alt", plan: nil))

        let unknown = AgyAccountIdentity.resolve(accounts: ["main"], planRecord: { _ in nil })
        #expect(unknown["main"] == AgyAccountIdentity(name: "agy", plan: nil))
    }

    @Test("Launcher account names that look like tokens are masked in agy names and duplicate disambiguators")
    func agyAccountNamesPassThroughSanitizer() throws {
        let skTokenName = "sk-live-0123456789abcdef"
        let longRunName = "a1b2c3d4e5f6a7b8c9d0e1f2a3b4"
        #expect(AgyAccountDiscovery.isValidAccountName(skTokenName))
        #expect(AgyAccountDiscovery.isValidAccountName(longRunName))
        let masked = TextSanitizer.redactedPlaceholder

        let records = [
            "main": try #require(AgyPlanRecord(jsonData: planJSON(account: "main", maskedEmail: "a***b"), account: "main")),
            skTokenName: try #require(AgyPlanRecord(jsonData: planJSON(account: skTokenName, maskedEmail: "a***b"), account: skTokenName))
        ]
        let identities = AgyAccountIdentity.resolve(accounts: ["main", skTokenName, longRunName], planRecord: { records[$0] })
        #expect(identities["main"] == AgyAccountIdentity(name: "a***b · main", plan: "Google AI Pro"))
        #expect(identities[skTokenName] == AgyAccountIdentity(name: "a***b · \(masked)", plan: "Google AI Pro"))
        #expect(identities[longRunName] == AgyAccountIdentity(name: masked, plan: nil))
        #expect(AgyAccountIdentity.fallbackName(forAccount: skTokenName) == masked)

        let pools = try AgyQuotaMapper.map(
            jsonData: FixtureLoader.loadData("agy-usage.json"),
            extraAccount: AgyExtraAccount(name: skTokenName, homeDirectory: "/tmp/t")
        )
        #expect(!pools.isEmpty)
        #expect(pools.allSatisfy { $0.displayName == masked })
        let encoded = String(data: try JSONEncoder().encode(pools), encoding: .utf8) ?? ""
        #expect(!encoded.contains(skTokenName))
    }

    @Test("Badge display names follow each provider's plan names and unknown plans are title-cased")
    func badgeDisplayNames() {
        let geminiID = "agy:Gemini Models"
        let cases: [(provider: ProviderID, plan: String, title: String, level: PlanBadgeLevel)] = [
            (.openai, "plus", "Plus", .entry),
            (.openai, "prolite", "Pro Lite", .top),
            (.openai, "pro_lite", "Pro Lite", .top),
            (.openai, "pro", "Pro", .top),
            (.openai, "team", "Team", .entry),
            (.openai, "business", "Business", .entry),
            (.openai, "enterprise", "Enterprise", .entry),
            (.openai, "free", "Free", .entry),
            (.anthropic, "default_claude_ai", "Pro", .entry),
            (.anthropic, "pro", "Pro", .entry),
            (.anthropic, "claude_pro", "Pro", .entry),
            (.anthropic, "max_5x", "Max 5x", .middle),
            (.anthropic2, "default_claude_max_5x", "Max 5x", .middle),
            (.anthropic, "max_20x", "Max 20x", .top),
            (.anthropic, "default_claude_max_20x", "Max 20x", .top),
            (.anthropic, "default_raven", "Team", .middle),
            (.anthropic, "team", "Team", .middle),
            (.anthropic, "team_standard", "Team", .middle),
            (.anthropic2, "team_premium", "Team Premium", .middle),
            (.anthropic, "ultra", "Ultra", .top),
            (.openai, "pro_max_custom", "Pro Max Custom", .entry),
            (.cursor, "pro", "Pro", .entry)
        ]
        for item in cases {
            let badge = PlanBadge(account: makeAccount(provider: item.provider, plan: item.plan))
            #expect(badge?.title == item.title, "\(item.provider.rawValue) \(item.plan)")
            #expect(badge?.level == item.level, "\(item.provider.rawValue) \(item.plan)")
        }

        let agyCases: [(plan: String, title: String, level: PlanBadgeLevel)] = [
            ("Google AI Ultra", "Ultra", .top),
            ("Google AI Pro", "Pro", .entry),
            ("Free", "Free", .entry),
            ("Google AI Plus", "Google AI Plus", .entry)
        ]
        for item in agyCases {
            for id in [geminiID, "agy:Claude and GPT models"] {
                let badge = PlanBadge(account: makeAccount(id: id, source: .agy, provider: .antigravity, plan: item.plan))
                #expect(badge?.title == item.title, "\(id) \(item.plan)")
                #expect(badge?.level == item.level, "\(id) \(item.plan)")
            }
        }

        #expect(PlanBadge(account: makeAccount(provider: .openai, plan: nil)) == nil)
        #expect(PlanBadge(account: makeAccount(provider: .openai, plan: "  ")) == nil)
    }

    @Test("Bare Ultra and Pro and the Antigravity starter quota match the full plan names in any letter case")
    func agyPlanAliases() throws {
        let pools = try AgyQuotaMapper.map(jsonData: FixtureLoader.loadData("agy-usage.json"))
        let aliases: [(plan: String, title: String, level: PlanBadgeLevel, gemini: Double)] = [
            ("Ultra", "Ultra", .top, 20),
            ("ULTRA", "Ultra", .top, 20),
            (" ultra ", "Ultra", .top, 20),
            ("Pro", "Pro", .entry, 1),
            ("pro", "Pro", .entry, 1),
            ("PRO", "Pro", .entry, 1),
            ("Antigravity Starter Quota", "Free", .entry, 1),
            ("antigravity starter quota", "Free", .entry, 1)
        ]
        for alias in aliases {
            let named = AgyQuotaMapper.applying(AgyAccountIdentity(name: "q***z", plan: alias.plan), to: pools)
            let gemini = try #require(named.first { $0.id == "agy:Gemini Models" })
            let claudeAndGPT = try #require(named.first { $0.id == "agy:Claude and GPT models" })
            #expect(PlanCapacity.automaticMultiplier(for: gemini) == alias.gemini, "\(alias.plan)")
            #expect(PlanCapacity.automaticMultiplier(for: claudeAndGPT) == 1, "\(alias.plan)")
            for pool in [gemini, claudeAndGPT] {
                #expect(PlanBadge(account: pool)?.title == alias.title, "\(alias.plan)")
                #expect(PlanBadge(account: pool)?.level == alias.level, "\(alias.plan)")
            }
        }

        let codexUltra = makeAccount(provider: .openai, plan: "Ultra")
        #expect(PlanBadge(account: codexUltra)?.title == "Ultra")
        #expect(PlanBadge(account: codexUltra)?.level == .entry)
        #expect(PlanCapacity.automaticMultiplier(for: codexUltra) == 1)
    }


    @Test("Badge levels split entry, middle and top tiers at 1 and 10")
    func badgeLevels() {
        #expect(PlanBadgeLevel(multiplier: 0.5) == .entry)
        #expect(PlanBadgeLevel(multiplier: 1) == .entry)
        #expect(PlanBadgeLevel(multiplier: 1.25) == .middle)
        #expect(PlanBadgeLevel(multiplier: 9.99) == .middle)
        #expect(PlanBadgeLevel(multiplier: 10) == .top)
        #expect(PlanBadgeLevel(multiplier: 20) == .top)
    }

    @Test("Abnormal plan multipliers fall back to safe defaults without crashing")
    func abnormalPlanMultipliersFallbackSafely() throws {
        let abnormalValues: [Double] = [
            .nan,
            .infinity,
            -.infinity,
            0,
            -1,
            -1e20,
            Double(Int.max),
            1e20,
            .greatestFiniteMagnitude
        ]
        for abnormal in abnormalValues {
            #expect(PlanCapacity.isValidMultiplier(abnormal) == false)
            #expect(PlanCapacity.formatMultiplier(abnormal) == "×1")
            #expect(PlanBadgeLevel(multiplier: abnormal) == .entry)
        }

        let claudeMax = makeAccount(id: "ocx:anthropic:max", provider: .anthropic, plan: "max_5x")
        let ultraGemini = makeAccount(id: "agy:Gemini Models", source: .agy, provider: .antigravity, plan: "Google AI Ultra")
        for abnormal in abnormalValues {
            #expect(PlanCapacity.effectiveMultiplier(for: claudeMax, overrides: [claudeMax.id: abnormal]) == 5)
            #expect(PlanCapacity.effectiveMultiplier(for: ultraGemini, overrides: [ultraGemini.id: abnormal]) == 20)
        }
        #expect(PlanCapacity.effectiveMultiplier(for: claudeMax, overrides: [claudeMax.id: 10]) == 10)

        let prefsJSON = #"{"capacityMultiplierOverrides":{"huge":1e30,"neg":-2,"zero":0,"valid":6.25}}"#
        let decodedPrefs = try JSONDecoder().decode(UserPreferences.self, from: Data(prefsJSON.utf8))
        #expect(decodedPrefs.capacityMultiplierOverrides == ["valid": 6.25])
    }
}

private struct PlanTierFixtureAgyClient: AgyDataClient {
    func fetchAccounts() async throws -> [QuotaAccount] {
        try AgyQuotaMapper.map(jsonData: FixtureLoader.loadData("agy-usage.json"))
    }

    func fetchAccounts(for extraAccount: AgyExtraAccount) async throws -> [QuotaAccount] {
        try AgyQuotaMapper.map(jsonData: FixtureLoader.loadData("agy-usage.json"), extraAccount: extraAccount)
    }
}

private struct PlanTierOfflineOcxClient: OcxDataClient {
    func fetchAccounts(refresh: Bool) async throws -> [QuotaAccount] {
        throw SourceError.daemonOffline(tool: "ocx")
    }

    func fetchUsage(range: UsageRange, surface: UsageSurface) async throws -> UsageReport {
        throw SourceError.daemonOffline(tool: "ocx")
    }
}
