import Darwin
import Foundation
import SQLite3
import Testing
@testable import QuotaCore

@Suite("Optional data sources")
struct OptionalDataSourcesTests {
    private func createTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("quota-optional-sources-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func writeMachOExecutable(at url: URL, marker: URL, fixture: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let cSource = """
        #include <stdio.h>
        int main(void) {
            FILE *m = fopen("\(marker.path)", "w");
            if (m) { fclose(m); }
            FILE *f = fopen("\(fixture.path)", "rb");
            if (!f) { return 1; }
            char buf[4096];
            size_t n;
            while ((n = fread(buf, 1, sizeof(buf), f)) > 0) {
                fwrite(buf, 1, n, stdout);
            }
            fclose(f);
            return 0;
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

    private func writeExecutable(at url: URL, script: String) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(script.utf8).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    private func createEmptySQLite(at url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK else {
            throw SourceError.databaseOpenFailed(summary: "failed to create test db")
        }
        sqlite3_close(db)
    }

    private func makeFixtureScript(
        toolMarker: URL,
        quotaFixture: URL,
        usageTodayFixture: URL?,
        usageAllFixture: URL?
    ) -> String {
        if let usageTodayFixture, let usageAllFixture {
            return """
            #!/bin/sh
            touch "\(toolMarker.path)"
            if [ "$1" = "account" ]; then
              cat "\(quotaFixture.path)"
              exit 0
            fi
            if [ "$1" = "usage" ]; then
              for arg in "$@"; do
                if [ "$arg" = "all" ]; then
                  cat "\(usageAllFixture.path)"
                  exit 0
                fi
              done
              cat "\(usageTodayFixture.path)"
              exit 0
            fi
            exit 1
            """
        }
        return """
        #!/bin/sh
        touch "\(toolMarker.path)"
        cat "\(quotaFixture.path)"
        """
    }

    private func makeIsolatedCoordinator(
        home: URL,
        extraBinDirs: [String] = [],
        preferences: UserPreferences = UserPreferences(),
        initialCache: AppSnapshotCache? = nil,
        shellFallbackRunner: ToolLocator.ShellFallbackRunner? = nil
    ) -> (coordinator: RefreshCoordinator, shellCounter: ShellCallCounter) {
        let counter = ShellCallCounter()
        let locator = ToolLocator(
            homeDirectory: home.path,
            extraBinDirectories: extraBinDirs,
            zstdDirectories: extraBinDirs,
            shellFallbackRunner: { tool in
                await counter.increment(tool)
                if let shellFallbackRunner {
                    return await shellFallbackRunner(tool)
                }
                return nil
            }
        )
        let runner = CommandRunner(
            locator: locator,
            customOcxPath: preferences.customOcxPath,
            customAgyPath: preferences.customAgyPath
        )
        let coordinator = RefreshCoordinator(
            preferences: preferences,
            commandRunner: runner,
            ocxClient: OcxCLIClient(runner: runner),
            agyClient: AgyCLIClient(runner: runner),
            codexReader: CodexHistoryReader(homeDirectory: home.path),
            codexRolloutReader: CodexRolloutReader(homeDirectory: home.path, toolLocator: locator),
            claudeReader: ClaudeHistoryReader(homeDirectory: home.path),
            agyHistoryReader: AgyHistoryReader(homeDirectory: home.path),
            agyTokenReader: AgyTokenHistoryReader(homeDirectory: home.path),
            agyAccountDiscovery: AgyAccountDiscovery(homeDirectory: home.path),
            cursorReader: CursorHistoryReader(homeDirectory: home.path),
            cacheStore: SnapshotCacheStore(fileURL: home.appendingPathComponent("cache/snapshot.json")),
            initialCache: initialCache
        )
        return (coordinator, counter)
    }

    @Test("The snapshot reports a completed availability probe only after the coordinator probes sources")
    func availabilityProbeMarksSnapshot() async throws {
        let home = try createTempDir()
        defer { try? FileManager.default.removeItem(at: home) }
        let (coordinator, _) = makeIsolatedCoordinator(home: home)

        #expect(CoordinatorSnapshot.makeSnapshot(from: nil, preferences: UserPreferences()).hasProbedSourceAvailability == false)
        #expect(await coordinator.currentSnapshot().hasProbedSourceAvailability == false)

        await coordinator.refreshQuotaSources()
        let probed = await coordinator.currentSnapshot()
        #expect(probed.hasProbedSourceAvailability)
        #expect(probed.sourceAvailability.state(for: .ocx) == .notInstalled)
    }

    @Test("Not-installed sources have no error state across snapshot and diagnostics")
    func notInstalledSourcesHaveNoErrors() async throws {
        let home = try createTempDir()
        defer { try? FileManager.default.removeItem(at: home) }

        let (coordinator, _) = makeIsolatedCoordinator(home: home)
        await coordinator.refreshNow(
            deepProbe: false,
            activeTab: .usage,
            visibleUsageRange: .all,
            includeHistory: true
        )
        await coordinator.refreshSource(.cursorHistory)

        let snap = await coordinator.currentSnapshot()
        for kind in DataSourceKind.allCases {
            #expect(snap.sourceAvailability.state(for: kind) == .notInstalled, "expected notInstalled for \(kind.rawValue)")
        }
        #expect(snap.ocxAccounts.lastError == nil)
        #expect(snap.ocxUsageToday.lastError == nil)
        #expect(snap.ocxUsageAll.lastError == nil)
        #expect(snap.agyAccounts.lastError == nil)
        #expect(snap.agyHistory.lastError == nil)
        #expect(snap.agyTokenHistory.lastError == nil)
        #expect(snap.codexHistory.lastError == nil)
        #expect(snap.codexTokenHistory.lastError == nil)
        #expect(snap.claudeHistory.lastError == nil)
        #expect(snap.cursorHistory.lastError == nil)
        #expect(snap.allQuotaAccounts.isEmpty)

        let diag = await coordinator.diagnosticsSnapshot()
        #expect(!diag.sources.isEmpty)
        let zh = Locale(identifier: "zh-Hans")
        let en = Locale(identifier: "en")
        for entry in diag.sources {
            #expect(entry.isError == false, "unexpected error in diagnostics for \(entry.label)")
            #expect(entry.statusKind == .notInstalled, "unexpected status \(entry.statusText) for \(entry.label)")
            #expect(entry.localizedStatusText(locale: zh) == "未安装", "unexpected status for \(entry.label)")
            #expect(entry.localizedStatusText(locale: en) == "Not installed", "unexpected status for \(entry.label)")
        }
        for file in diag.localFiles where file.labelKind != .quotaSnapshotCache {
            #expect(!file.isMissingError)
            #expect(file.availability == .notInstalled)
        }
    }

    @Test("Installed failing source keeps its error while missing sources stay silent")
    func installedFailingSourceStillShowsError() async throws {
        let home = try createTempDir()
        defer { try? FileManager.default.removeItem(at: home) }

        let claudeDir = home.appendingPathComponent(".claude", isDirectory: true)
        try FileManager.default.createDirectory(at: claudeDir, withIntermediateDirectories: true)
        try Data("{corrupt json".utf8).write(to: claudeDir.appendingPathComponent("stats-cache.json"))

        let (coordinator, _) = makeIsolatedCoordinator(home: home)
        await coordinator.refreshNow(
            deepProbe: false,
            activeTab: .usage,
            visibleUsageRange: .all,
            includeHistory: true
        )

        let snap = await coordinator.currentSnapshot()
        #expect(snap.sourceAvailability.state(for: .claude) == .installed)
        #expect(snap.claudeHistory.lastError != nil)
        #expect(snap.sourceAvailability.state(for: .ocx) == .notInstalled)
        #expect(snap.sourceAvailability.state(for: .agy) == .notInstalled)
        #expect(snap.sourceAvailability.state(for: .codex) == .notInstalled)
        #expect(snap.sourceAvailability.state(for: .cursor) == .notInstalled)
        #expect(snap.ocxAccounts.lastError == nil)
        #expect(snap.agyAccounts.lastError == nil)
        #expect(snap.codexHistory.lastError == nil)
        #expect(snap.cursorHistory.lastError == nil)

        let diag = await coordinator.diagnosticsSnapshot()
        let claudeEntry = try #require(diag.sources.first { $0.labelKind == .claudeHistory })
        #expect(claudeEntry.isError == true)
        let agyEntry = try #require(diag.sources.first { $0.labelKind == .agyQuota })
        #expect(agyEntry.isError == false)
        #expect(agyEntry.statusKind == .notInstalled)
        #expect(agyEntry.localizedStatusText(locale: Locale(identifier: "zh-Hans")) == "未安装")
    }

    @Test("Antigravity history folders without agy CLI enable history without quota CLI error")
    func agyHistoryOnlyWithoutBinary() async throws {
        let home = try createTempDir()
        defer { try? FileManager.default.removeItem(at: home) }

        let agyConvDir = home.appendingPathComponent(".gemini/antigravity/conversations", isDirectory: true)
        try FileManager.default.createDirectory(at: agyConvDir, withIntermediateDirectories: true)

        let (coordinator, _) = makeIsolatedCoordinator(home: home)
        await coordinator.refreshNow(includeHistory: true)
        let snap = await coordinator.currentSnapshot()
        #expect(snap.sourceAvailability.state(for: .agy) == .installed)
        #expect(snap.sourceAvailability.agyQuotaToolInstalled == false)
        #expect(snap.sourceAvailability.agyHistoryRootInstalled == true)
        #expect(snap.agyAccounts.lastError == nil)

        let diag = await coordinator.diagnosticsSnapshot()
        let agyQuota = try #require(diag.sources.first { $0.labelKind == .agyQuota })
        #expect(agyQuota.isError == false)
        #expect(agyQuota.statusKind == .notInstalled)
    }

    @Test("Disabled sources run no subprocess, read no files, drop cached values, and recover when re-enabled")
    func disabledSourcesRunNothingAndDropCaches() async throws {
        let home = try createTempDir()
        defer { try? FileManager.default.removeItem(at: home) }

        let binDir = home.appendingPathComponent("bin", isDirectory: true)
        let fixturesDir = home.appendingPathComponent("fixtures", isDirectory: true)
        try FileManager.default.createDirectory(at: fixturesDir, withIntermediateDirectories: true)

        let ocxQuotaFixture = fixturesDir.appendingPathComponent("ocx-quota.json")
        let ocxTodayFixture = fixturesDir.appendingPathComponent("ocx-today.json")
        let ocxAllFixture = fixturesDir.appendingPathComponent("ocx-all.json")
        let agyQuotaFixture = fixturesDir.appendingPathComponent("agy-quota.json")
        try FixtureLoader.loadData("ocx-account-list-quota.json").write(to: ocxQuotaFixture)
        try FixtureLoader.loadData("ocx-usage-today.json").write(to: ocxTodayFixture)
        try FixtureLoader.loadData("ocx-usage-all.json").write(to: ocxAllFixture)
        try FixtureLoader.loadData("agy-usage.json").write(to: agyQuotaFixture)

        let ocxMarker = home.appendingPathComponent("ocx-ran.marker")
        let agyMarker = home.appendingPathComponent("agy-ran.marker")
        try writeExecutable(
            at: binDir.appendingPathComponent("ocx"),
            script: makeFixtureScript(
                toolMarker: ocxMarker,
                quotaFixture: ocxQuotaFixture,
                usageTodayFixture: ocxTodayFixture,
                usageAllFixture: ocxAllFixture
            )
        )
        try writeMachOExecutable(
            at: binDir.appendingPathComponent("agy"),
            marker: agyMarker,
            fixture: agyQuotaFixture
        )

        let claudeFile = home.appendingPathComponent(".claude/stats-cache.json")
        try FileManager.default.createDirectory(at: claudeFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FixtureLoader.loadData("claude-stats-cache.json").write(to: claudeFile)
        chmod(claudeFile.path, 0o000)
        defer { chmod(claudeFile.path, 0o644) }

        let codexDB = home.appendingPathComponent(".codex/state_5.sqlite")
        try createEmptySQLite(at: codexDB)
        chmod(codexDB.path, 0o000)
        defer { chmod(codexDB.path, 0o644) }

        let agyDB = home.appendingPathComponent(".gemini/antigravity-cli/conversation_summaries.db")
        try createEmptySQLite(at: agyDB)
        chmod(agyDB.path, 0o000)
        defer { chmod(agyDB.path, 0o644) }

        let cursorDB = home.appendingPathComponent(".cursor/ai-tracking/ai-code-tracking.db")
        try createEmptySQLite(at: cursorDB)
        chmod(cursorDB.path, 0o000)
        defer { chmod(cursorDB.path, 0o644) }

        let cachedOcxAccounts = try OcxQuotaMapper.map(jsonData: FixtureLoader.loadData("ocx-account-list-quota.json"))
        let cachedAgyAccounts = try AgyQuotaMapper.map(jsonData: FixtureLoader.loadData("agy-usage.json"))
        let cachedUsageToday = try OcxUsageMapper.map(
            jsonData: FixtureLoader.loadData("ocx-usage-today.json"),
            expectedRange: .today,
            expectedSurface: .all
        )
        let cachedClaude = try ClaudeHistoryReader.decode(jsonData: FixtureLoader.loadData("claude-stats-cache.json"))
        let seededCache = AppSnapshotCache(
            savedAt: Date(),
            ocxAccounts: SourceFetchState(value: cachedOcxAccounts, fetchedAt: Date()),
            agyAccounts: SourceFetchState(value: cachedAgyAccounts, fetchedAt: Date()),
            agyExtraAccounts: ["work": SourceFetchState(value: cachedAgyAccounts, fetchedAt: Date())],
            ocxUsageToday: SourceFetchState(value: cachedUsageToday, fetchedAt: Date()),
            ocxUsageAll: SourceFetchState(value: cachedUsageToday, fetchedAt: Date()),
            claudeHistory: SourceFetchState(value: cachedClaude, fetchedAt: Date()),
            cursorHistory: SourceFetchState(
                value: CursorLocalSummary(composerRecordCount: 4, trackingRowCount: 9, hasLocalDatabase: true),
                fetchedAt: Date()
            )
        )

        let allDisabled = UserPreferences(disabledSources: Set(DataSourceKind.allCases))
        let (coordinator, shellCounter) = makeIsolatedCoordinator(
            home: home,
            extraBinDirs: [binDir.path],
            preferences: allDisabled,
            initialCache: seededCache
        )

        let cachedSnap = await coordinator.currentSnapshot()
        #expect(cachedSnap.ocxAccounts.value == nil)
        #expect(cachedSnap.agyAccounts.value == nil)
        #expect(cachedSnap.agyExtraAccounts.isEmpty)
        #expect(cachedSnap.ocxUsageToday.value == nil)
        #expect(cachedSnap.ocxUsageAll.value == nil)
        #expect(cachedSnap.claudeHistory.value == nil)
        #expect(cachedSnap.cursorHistory.value == nil)
        #expect(cachedSnap.allQuotaAccounts.isEmpty)

        await coordinator.refreshNow(
            deepProbe: true,
            activeTab: .usage,
            visibleUsageRange: .all,
            includeHistory: true
        )
        await coordinator.onPanelOpened(activeTab: .usage, usageRange: .all)
        for key in [
            RefreshSourceKey.ocxAccounts,
            .agyAccounts,
            .ocxUsage(.today, .all),
            .ocxUsage(.all, .all),
            .codexHistory,
            .codexTokenHistory,
            .claudeHistory,
            .agyHistory,
            .agyTokenHistory,
            .cursorHistory
        ] {
            await coordinator.refreshSource(key)
        }
        _ = await coordinator.toolDiscoverySnapshot()
        let diag = await coordinator.diagnosticsSnapshot()
        let dumped = await coordinator.dumpLiveSnapshot()

        #expect(!FileManager.default.fileExists(atPath: ocxMarker.path))
        #expect(!FileManager.default.fileExists(atPath: agyMarker.path))
        #expect(await shellCounter.totalCalls() == 0)

        #expect(dumped.ocxAccounts.value == nil && dumped.ocxAccounts.lastError == nil)
        #expect(dumped.agyAccounts.value == nil && dumped.agyAccounts.lastError == nil)
        #expect(dumped.history.claudeCode.value == nil && dumped.history.claudeCode.lastError == nil)
        #expect(dumped.history.codexPreOcx.lastError == nil)
        #expect(dumped.history.codexTokens.lastError == nil)
        #expect(dumped.history.antigravity.lastError == nil)
        #expect(dumped.history.antigravityTokens.lastError == nil)
        #expect(dumped.history.cursor.value == nil && dumped.history.cursor.lastError == nil)

        for entry in diag.sources {
            #expect(entry.isError == false)
            #expect(entry.statusKind == .disabled)
            #expect(entry.localizedStatusText(locale: Locale(identifier: "zh-Hans")) == "已关闭")
        }
        for file in diag.localFiles where file.labelKind != .quotaSnapshotCache {
            #expect(file.availability == .disabled)
            #expect(file.exists == false)
            #expect(!file.isMissingError)
        }

        chmod(claudeFile.path, 0o644)
        await coordinator.updatePreferences(UserPreferences(disabledSources: [.agy, .codex, .cursor]))
        await coordinator.refreshNow(includeHistory: true)
        let afterEnable = await coordinator.currentSnapshot()
        #expect(afterEnable.sourceAvailability.state(for: .ocx) == .installed)
        #expect(afterEnable.sourceAvailability.state(for: .claude) == .installed)
        #expect(FileManager.default.fileExists(atPath: ocxMarker.path))
        #expect(!FileManager.default.fileExists(atPath: agyMarker.path))
        #expect(!(afterEnable.ocxAccounts.value ?? []).isEmpty)
        #expect(afterEnable.claudeHistory.value?.totalTokensIncludingCache != nil)
        #expect(afterEnable.agyAccounts.value == nil)

        try? FileManager.default.removeItem(at: ocxMarker)
        await coordinator.updatePreferences(UserPreferences(disabledSources: [.ocx, .agy, .codex, .claude, .cursor]))
        let afterDisable = await coordinator.currentSnapshot()
        #expect(afterDisable.ocxAccounts.value == nil)
        #expect(afterDisable.ocxUsageToday.value == nil)
        #expect(afterDisable.claudeHistory.value == nil)
        #expect(afterDisable.allQuotaAccounts.isEmpty)

        await coordinator.refreshNow(includeHistory: true)
        #expect(!FileManager.default.fileExists(atPath: ocxMarker.path))
    }

    @Test("Disabled and not-installed quota sources are hidden from FocusAggregator")
    func hiddenFromFocusAggregation() {
        let lowOcx = QuotaAccount(
            id: "ocx:openai:low",
            source: .ocx,
            provider: .openai,
            accountKind: .codexPool,
            displayName: "LowPool",
            isActive: true,
            primaryWindows: [QuotaWindow(id: "w", label: "周", kind: .weekly, metric: .utilization(usedFraction: 0.97))]
        )
        let lowAgy = QuotaAccount(
            id: "agy:Gemini Models",
            source: .agy,
            provider: .googleAntigravity,
            accountKind: .modelGroup,
            displayName: "agy",
            isActive: true,
            primaryWindows: [QuotaWindow(id: "g", label: "5小时", kind: .fiveHour, metric: .utilization(usedFraction: 0.98))]
        )
        let ocxErrorState = SourceFetchState(value: [lowOcx], fetchedAt: Date(), lastError: .daemonOffline(tool: "ocx"))
        let agyErrorState = SourceFetchState(value: [lowAgy], fetchedAt: Date(), lastError: .binaryNotFound(tool: "agy"))

        let bothDisabled = FocusAggregator.evaluate(
            ocxState: ocxErrorState,
            agyState: agyErrorState,
            preferences: UserPreferences(disabledSources: [.ocx, .agy])
        )
        #expect(bothDisabled.resolvedPinnedIDs.isEmpty)
        #expect(bothDisabled.overallRemainingFraction == nil)
        #expect(bothDisabled.alertLevel == .none)
        #expect(bothDisabled.ocxTrack.isOffline == false)
        #expect(bothDisabled.agyTrack.isOffline == false)
        #expect(bothDisabled.summaryText(direction: .remaining, locale: Locale(identifier: "zh-Hans")) == "AI 额度，暂无可用数据")
        #expect(bothDisabled.summaryText(direction: .remaining, locale: Locale(identifier: "en")) == "AI Quota, no data available")

        let onlyOcxInstalled = SourceInstallationState(
            availability: [.ocx: .installed, .agy: .notInstalled, .codex: .notInstalled, .claude: .notInstalled, .cursor: .notInstalled],
            agyQuotaToolInstalled: false,
            agyHistoryRootInstalled: false
        )
        let ocxOnly = FocusAggregator.evaluate(
            ocxState: SourceFetchState(value: [lowOcx], fetchedAt: Date()),
            agyState: agyErrorState,
            preferences: UserPreferences(hasCustomizedPins: true, pinnedAccountIDs: [lowOcx.id, lowAgy.id]),
            sourceAvailability: onlyOcxInstalled
        )
        #expect(ocxOnly.resolvedPinnedIDs == Set([lowOcx.id]))
        #expect(ocxOnly.agyTrack.remainingFraction == nil)
        #expect(ocxOnly.agyTrack.isOffline == false)
        #expect(ocxOnly.ocxTrack.remainingFraction != nil)
    }

    @Test("Re-detection picks up ocx and agy on a later refresh without restarting")
    func redetectionAfterToolAppears() async throws {
        let home = try createTempDir()
        defer { try? FileManager.default.removeItem(at: home) }

        let binDir = home.appendingPathComponent("later-bin", isDirectory: true)
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)

        let fixturesDir = home.appendingPathComponent("fixtures", isDirectory: true)
        try FileManager.default.createDirectory(at: fixturesDir, withIntermediateDirectories: true)
        let ocxQuotaFixture = fixturesDir.appendingPathComponent("ocx-quota.json")
        let agyQuotaFixture = fixturesDir.appendingPathComponent("agy-quota.json")
        try FixtureLoader.loadData("ocx-account-list-quota.json").write(to: ocxQuotaFixture)
        try FixtureLoader.loadData("agy-usage.json").write(to: agyQuotaFixture)

        let (coordinator, _) = makeIsolatedCoordinator(home: home, extraBinDirs: [binDir.path])

        await coordinator.refreshQuotaSources()
        let beforeInstall = await coordinator.currentSnapshot()
        #expect(beforeInstall.sourceAvailability.state(for: .ocx) == .notInstalled)
        #expect(beforeInstall.sourceAvailability.state(for: .agy) == .notInstalled)
        #expect(beforeInstall.ocxAccounts.lastError == nil)
        #expect(beforeInstall.agyAccounts.lastError == nil)
        #expect(beforeInstall.allQuotaAccounts.isEmpty)

        let ocxMarker = home.appendingPathComponent("ocx-later.marker")
        let agyMarker = home.appendingPathComponent("agy-later.marker")
        try writeExecutable(
            at: binDir.appendingPathComponent("ocx"),
            script: makeFixtureScript(
                toolMarker: ocxMarker,
                quotaFixture: ocxQuotaFixture,
                usageTodayFixture: nil,
                usageAllFixture: nil
            )
        )
        try writeMachOExecutable(
            at: binDir.appendingPathComponent("agy"),
            marker: agyMarker,
            fixture: agyQuotaFixture
        )

        await coordinator.refreshQuotaSources()
        let afterInstall = await coordinator.currentSnapshot()
        #expect(afterInstall.sourceAvailability.state(for: .ocx) == .installed)
        #expect(afterInstall.sourceAvailability.state(for: .agy) == .installed)
        #expect(afterInstall.sourceAvailability.agyQuotaToolInstalled == true)
        #expect(!(afterInstall.ocxAccounts.value ?? []).isEmpty)
        #expect(!(afterInstall.agyAccounts.value ?? []).isEmpty)
        #expect(afterInstall.ocxAccounts.lastError == nil)
        #expect(afterInstall.agyAccounts.lastError == nil)
    }

    @Test("disabledSources decodes leniently from missing keys, wrong types, and unknown values")
    func lenientDisabledSourcesDecoding() throws {
        let missingJSON = """
        {"displayDirection": "used"}
        """
        let missingPrefs = try JSONDecoder().decode(UserPreferences.self, from: Data(missingJSON.utf8))
        #expect(missingPrefs.displayDirection == .used)
        #expect(missingPrefs.disabledSources.isEmpty)

        let nullJSON = """
        {"disabledSources": null}
        """
        let nullPrefs = try JSONDecoder().decode(UserPreferences.self, from: Data(nullJSON.utf8))
        #expect(nullPrefs.disabledSources.isEmpty)

        let wrongTypeJSON = """
        {"disabledSources": "ocx", "launchAtLogin": true}
        """
        let wrongTypePrefs = try JSONDecoder().decode(UserPreferences.self, from: Data(wrongTypeJSON.utf8))
        #expect(wrongTypePrefs.disabledSources.isEmpty)
        #expect(wrongTypePrefs.launchAtLogin == true)

        let mixedArrayJSON = """
        {"disabledSources": ["ocx", "future_provider", 123, null, {"nested": true}, "cursor"]}
        """
        let mixedPrefs = try JSONDecoder().decode(UserPreferences.self, from: Data(mixedArrayJSON.utf8))
        #expect(mixedPrefs.disabledSources == Set([.ocx, .cursor]))

        let roundTrip = UserPreferences(disabledSources: Set(DataSourceKind.allCases))
        let encoded = try JSONEncoder().encode(roundTrip)
        let decoded = try JSONDecoder().decode(UserPreferences.self, from: encoded)
        #expect(decoded.disabledSources == Set(DataSourceKind.allCases))
    }

    @Test("PanelUsageStatusHelper ignores errors and refresh state for not-installed and disabled sources")
    func panelUsageStatusHelperIgnoresInactiveSources() {
        var snap = CoordinatorSnapshot()
        snap.sourceAvailability = SourceInstallationState(
            availability: [
                .ocx: .notInstalled,
                .agy: .disabled,
                .codex: .notInstalled,
                .claude: .installed,
                .cursor: .notInstalled
            ],
            agyQuotaToolInstalled: false,
            agyHistoryRootInstalled: false
        )
        snap.ocxAccounts = SourceFetchState(isRefreshing: true, lastError: .binaryNotFound(tool: "ocx"))
        snap.agyAccounts = SourceFetchState(isRefreshing: true, lastError: .binaryNotFound(tool: "agy"))
        snap.codexTokenHistory = SourceFetchState(isRefreshing: true, lastError: .decodeFailed(summary: "bad codex"))
        snap.claudeHistory = SourceFetchState(isRefreshing: false, lastError: .decodeFailed(summary: "bad claude"))

        #expect(PanelUsageStatusHelper.isTabRefreshing(tab: .quota, range: .today, isComputingOverview: false, snapshot: snap) == false)
        #expect(PanelUsageStatusHelper.isTabRefreshing(tab: .usage, range: .all, isComputingOverview: false, snapshot: snap) == false)
        let quotaTooltip = PanelUsageStatusHelper.errorTooltip(tab: .quota, range: .today, snapshot: snap)
        #expect(quotaTooltip == nil)
        let usageTooltip = try! #require(PanelUsageStatusHelper.errorTooltip(tab: .usage, range: .all, snapshot: snap))
        #expect(usageTooltip.contains("Claude"))
        #expect(!usageTooltip.contains("ocx"))
        #expect(!usageTooltip.contains("Antigravity"))
        #expect(!usageTooltip.contains("Codex"))
    }

    @Test("Disabling Codex or agy clears per-file caches and prevents persisting or loading disabled source caches")
    func disabledSourcesClearAndFilterPerFileCaches() async throws {
        let home = try createTempDir()
        defer { try? FileManager.default.removeItem(at: home) }

        let utc = TimeZone(identifier: "UTC")!
        let rolloutEntry = CodexRolloutFileCacheEntry(
            readerVersion: CodexRolloutReader.currentReaderVersion,
            fingerprint: CodexRolloutFileFingerprint(
                pathHash: "abc123def4567890",
                fileSize: 120,
                mtimeSec: 1_784_887_200,
                mtimeNsec: 0,
                device: 1,
                inode: 2
            ),
            threadID: "t-disabled",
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
        let agyEntry = AgyTokenFileCacheEntry(
            readerVersion: AgyTokenHistoryReader.currentReaderVersion,
            timeZoneIdentifier: utc.identifier,
            priceCatalogVersion: ModelPriceCatalog.version,
            fingerprint: AgyTokenDBFingerprint(
                rootIndex: 0,
                fileHash: "1122334455667788",
                fileSize: 4096,
                mtimeSec: 1_784_887_200,
                mtimeNsec: 0,
                walSize: nil,
                walMtimeSec: nil,
                walMtimeNsec: nil
            ),
            dailyBuckets: [
                AgyTokenDayPoint(
                    date: "2026-07-24",
                    steps: 1,
                    nonCachedInputTokens: 50,
                    outputTokens: 10,
                    cacheReadTokens: 0,
                    cacheWriteTokens: 0,
                    thinkingTokens: 0,
                    models: []
                )
            ]
        )
        let emptyCodexSummary = CodexRolloutHistorySummary(
            cutoffDate: nil,
            totals: CodexRolloutTotals(),
            span: nil,
            threadCount: 0,
            mainThreadCount: 0,
            subagentThreadCount: 0,
            straddlingThreadCount: 0,
            resolvedFileCount: 0,
            models: [],
            dailyByDate: []
        )
        let emptyAgySummary = AgyTokenHistorySummary(
            totals: AgyTokenTotals(),
            span: nil,
            scannedDatabaseCount: 0,
            failedDatabaseCount: 0,
            models: [],
            dailyByDate: []
        )
        let cacheURL = home.appendingPathComponent("cache/snapshot.json")
        let cacheStore = SnapshotCacheStore(fileURL: cacheURL)
        let seededCache = AppSnapshotCache(
            schemaVersion: AppSnapshotCache.currentSchemaVersion,
            savedAt: Date(),
            ocxAccounts: SourceFetchState(staleAfterSeconds: 240),
            agyAccounts: SourceFetchState(staleAfterSeconds: 600),
            ocxUsageToday: SourceFetchState(staleAfterSeconds: 300),
            codexTokenHistory: SourceFetchState(
                value: emptyCodexSummary,
                fetchedAt: Date(),
                staleAfterSeconds: 1800
            ),
            agyTokenHistory: SourceFetchState(
                value: emptyAgySummary,
                fetchedAt: Date(),
                staleAfterSeconds: 600
            ),
            historyFileStamps: [
                "codexHistory": HistoryFileStamp(path: "/Users/alice/.codex/state_5.sqlite", modificationDate: Date()),
                "codexTokenHistory": HistoryFileStamp(path: "/Users/alice/.codex/state_5.sqlite", modificationDate: Date()),
                "agyHistory": HistoryFileStamp(path: "work", modificationDate: Date()),
                "claudeHistory": HistoryFileStamp(path: nil, modificationDate: Date())
            ],
            codexRolloutFileCache: ["abc123def4567890": rolloutEntry],
            codexRolloutReaderVersion: CodexRolloutReader.currentReaderVersion,
            codexRolloutCutoffDate: Date(timeIntervalSince1970: 1_784_937_600),
            codexRolloutTimeZoneIdentifier: utc.identifier,
            agyTokenFileCache: ["0:1122334455667788": agyEntry],
            agyTokenReaderVersion: AgyTokenHistoryReader.currentReaderVersion,
            agyTokenTimeZoneIdentifier: utc.identifier
        )
        try cacheStore.save(seededCache)

        let enabledCoordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: OcxCLIClient(runner: CommandRunner(locator: ToolLocator(homeDirectory: home.path, extraBinDirectories: [], zstdDirectories: []))),
            agyClient: AgyCLIClient(runner: CommandRunner(locator: ToolLocator(homeDirectory: home.path, extraBinDirectories: [], zstdDirectories: []))),
            codexReader: CodexHistoryReader(homeDirectory: home.path, timeZone: utc),
            codexRolloutReader: CodexRolloutReader(homeDirectory: home.path, timeZone: utc),
            claudeReader: ClaudeHistoryReader(homeDirectory: home.path),
            agyHistoryReader: AgyHistoryReader(homeDirectory: home.path),
            agyTokenReader: AgyTokenHistoryReader(homeDirectory: home.path, timeZone: utc),
            agyAccountDiscovery: AgyAccountDiscovery(homeDirectory: home.path),
            cursorReader: CursorHistoryReader(homeDirectory: home.path),
            cacheStore: cacheStore
        )
        await enabledCoordinator.loadCachedSnapshot()
        await enabledCoordinator.updatePreferences(UserPreferences(disabledSources: [.codex, .agy]))

        let afterDisable = try #require(cacheStore.load())
        #expect(afterDisable.codexRolloutFileCache.isEmpty)
        #expect(afterDisable.codexRolloutTimeZoneIdentifier == nil)
        #expect(afterDisable.agyTokenFileCache.isEmpty)
        #expect(afterDisable.agyTokenTimeZoneIdentifier == nil)
        #expect(afterDisable.historyFileStamps["codexHistory"] == nil)
        #expect(afterDisable.historyFileStamps["codexTokenHistory"] == nil)
        #expect(afterDisable.historyFileStamps["agyHistory"] == nil)
        #expect(afterDisable.historyFileStamps["claudeHistory"] != nil)

        try cacheStore.save(seededCache)
        let disabledOnLaunch = RefreshCoordinator(
            preferences: UserPreferences(disabledSources: [.codex, .agy]),
            ocxClient: OcxCLIClient(runner: CommandRunner(locator: ToolLocator(homeDirectory: home.path, extraBinDirectories: [], zstdDirectories: []))),
            agyClient: AgyCLIClient(runner: CommandRunner(locator: ToolLocator(homeDirectory: home.path, extraBinDirectories: [], zstdDirectories: []))),
            codexReader: CodexHistoryReader(homeDirectory: home.path, timeZone: utc),
            codexRolloutReader: CodexRolloutReader(homeDirectory: home.path, timeZone: utc),
            claudeReader: ClaudeHistoryReader(homeDirectory: home.path),
            agyHistoryReader: AgyHistoryReader(homeDirectory: home.path),
            agyTokenReader: AgyTokenHistoryReader(homeDirectory: home.path, timeZone: utc),
            agyAccountDiscovery: AgyAccountDiscovery(homeDirectory: home.path),
            cursorReader: CursorHistoryReader(homeDirectory: home.path),
            cacheStore: cacheStore
        )
        await disabledOnLaunch.loadCachedSnapshot()
        await disabledOnLaunch.updatePreferences(UserPreferences(ocxPollIntervalSeconds: 30, disabledSources: [.codex, .agy]))

        let afterLoadWhileDisabled = try #require(cacheStore.load())
        #expect(afterLoadWhileDisabled.codexRolloutFileCache.isEmpty)
        #expect(afterLoadWhileDisabled.codexRolloutTimeZoneIdentifier == nil)
        #expect(afterLoadWhileDisabled.agyTokenFileCache.isEmpty)
        #expect(afterLoadWhileDisabled.agyTokenTimeZoneIdentifier == nil)
        #expect(afterLoadWhileDisabled.historyFileStamps["codexHistory"] == nil)
        #expect(afterLoadWhileDisabled.historyFileStamps["codexTokenHistory"] == nil)
        #expect(afterLoadWhileDisabled.historyFileStamps["agyHistory"] == nil)
        #expect(afterLoadWhileDisabled.historyFileStamps["claudeHistory"] != nil)

        let rawJSON = String(decoding: try Data(contentsOf: cacheURL), as: UTF8.self)
        #expect(!rawJSON.contains("abc123def4567890"))
        #expect(!rawJSON.contains("1122334455667788"))
        #expect(!rawJSON.contains("/Users/"))
    }
}

private actor ShellCallCounter {
    private var count = 0

    func increment(_: ManagedTool) {
        count += 1
    }

    func totalCalls() -> Int {
        count
    }
}
