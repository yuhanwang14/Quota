import Foundation
import QuotaShared
import Testing
@testable import QuotaCore

@Suite("App Language & Migration")
struct QuotaCoreLocalizationTests {
    @Test("New preferences default to system and existing preferences without appLanguage migrate to simplifiedChinese")
    func appLanguageDefaultsAndMigration() throws {
        let fresh = UserPreferences()
        #expect(fresh.appLanguage == .system)

        let legacyJSON = Data(#"{"displayDirection":"used","ocxPollIntervalSeconds":10,"agyPollIntervalSeconds":30}"#.utf8)
        let decodedLegacy = try JSONDecoder().decode(UserPreferences.self, from: legacyJSON)
        #expect(decodedLegacy.appLanguage == .simplifiedChinese)

        let explicitEnglishJSON = Data(#"{"appLanguage":"english"}"#.utf8)
        let decodedEnglish = try JSONDecoder().decode(UserPreferences.self, from: explicitEnglishJSON)
        #expect(decodedEnglish.appLanguage == .english)

        let explicitSystemJSON = Data(#"{"appLanguage":"system"}"#.utf8)
        let decodedSystem = try JSONDecoder().decode(UserPreferences.self, from: explicitSystemJSON)
        #expect(decodedSystem.appLanguage == .system)

        let suiteName = "com.yuhanwang.quota.tests.lang.\(UUID().uuidString)"
        let key = "prefs"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = PreferencesStore(suiteName: suiteName, preferencesKey: key)
        let brandNew = store.load()
        #expect(brandNew.appLanguage == .system)
        #expect(defaults.data(forKey: key) == nil)

        defaults.set(legacyJSON, forKey: key)
        let migrated = store.load()
        #expect(migrated.appLanguage == .simplifiedChinese)
        #expect(migrated.displayDirection == .used)

        let persistedData = try #require(defaults.data(forKey: key))
        let persisted = try JSONDecoder().decode(UserPreferences.self, from: persistedData)
        #expect(persisted.appLanguage == .simplifiedChinese)

        var updated = migrated
        updated.appLanguage = .system
        store.save(updated)
        #expect(store.load().appLanguage == .system)
    }

    @Test("System language resolves zh-Hans or en and falls back to en")
    func systemLanguageResolution() {
        #expect(AppLanguage.resolveSystemLanguageCode(preferredLanguages: ["zh-Hans-CN", "en-US"]) == "zh-Hans")
        #expect(AppLanguage.resolveSystemLanguageCode(preferredLanguages: ["zh-CN"]) == "zh-Hans")
        #expect(AppLanguage.resolveSystemLanguageCode(preferredLanguages: ["en-US", "zh-Hans-CN"]) == "en")
        #expect(AppLanguage.resolveSystemLanguageCode(preferredLanguages: ["ja-JP", "fr-FR"]) == "en")
        #expect(AppLanguage.resolveSystemLanguageCode(preferredLanguages: []) == "en")

        #expect(AppLanguage.system.resolvedLanguageCode(preferredLanguages: ["zh-Hans-CN"]) == "zh-Hans")
        #expect(AppLanguage.system.resolvedLocale(preferredLanguages: ["zh-Hans-CN"]).identifier == "zh-Hans")
        #expect(AppLanguage.system.resolvedLanguageCode(preferredLanguages: ["fr-FR"]) == "en")
        #expect(AppLanguage.english.resolvedLanguageCode(preferredLanguages: ["zh-Hans-CN"]) == "en")
        #expect(AppLanguage.simplifiedChinese.resolvedLanguageCode(preferredLanguages: ["en-US"]) == "zh-Hans")
    }

    @Test("QuotaCore lproj sub-bundles resolve distinct strings for en and zh-Hans")
    func quotaCoreLprojSubbundles() {
        #expect(AppLanguage.system.displayTitle(in: "en") == "System")
        #expect(AppLanguage.system.displayTitle(in: "zh-Hans") == "跟随系统")
        #expect(AppLanguage.english.displayTitle(in: "en") == "English")
        #expect(AppLanguage.english.displayTitle(in: "zh-Hans") == "English")
        #expect(AppLanguage.simplifiedChinese.displayTitle(in: "en") == "简体中文")
        #expect(AppLanguage.simplifiedChinese.displayTitle(in: "zh-Hans") == "简体中文")
    }

    @Test("Explicit zh-Hans locale localizes heatmap months, pool windows, and provider rows regardless of process locale")
    func explicitLocaleOverridesProcessLocale() {
        let zh = Locale(identifier: "zh-Hans")
        let en = Locale(identifier: "en")

        let dec = OverviewHeatmapMonthLabel(id: "m12", columnIndex: 0, month: 12)
        let jan = OverviewHeatmapMonthLabel(id: "m1", columnIndex: 4, month: 1)
        #expect(dec.title(locale: zh) == "12月")
        #expect(jan.title(locale: zh) == "1月")
        #expect(dec.title(locale: en) == "Dec")
        #expect(jan.title(locale: en) == "Jan")

        let modelScopedPool = QuotaWindow(
            id: "pool2",
            label: "Claude & GPT",
            kind: .modelScoped,
            metric: .utilization(usedFraction: 0.4)
        )
        let rawAgyBucket = QuotaWindow(
            id: "w1",
            label: "Claude and GPT models",
            kind: .custom,
            metric: .utilization(usedFraction: 0.5)
        )
        let geminiPool = QuotaWindow(
            id: "pool1",
            label: "Gemini",
            kind: .modelScoped,
            metric: .utilization(usedFraction: 0.2)
        )
        #expect(modelScopedPool.localizedLabel(locale: zh) == "Claude 与 GPT")
        #expect(modelScopedPool.localizedLabel(locale: en) == "Claude & GPT")
        #expect(rawAgyBucket.localizedLabel(locale: zh) == "Claude 与 GPT")
        #expect(rawAgyBucket.localizedLabel(locale: en) == "Claude & GPT")
        #expect(geminiPool.localizedLabel(locale: zh) == "Gemini")

        let providerRow = OverviewBreakdownRow(
            id: "provider:anthropic2",
            key: "anthropic2",
            displayName: "Anthropic Slot 2",
            shareRatio: 0.5,
            totalTokens: 1_000,
            estimatedCostUsd: 1.0,
            excludedRequests: 0,
            requests: 10,
            measuredRequests: 10
        )
        #expect(providerRow.localizedDisplayName(locale: zh) == "Anthropic 槽2")
        #expect(providerRow.localizedDisplayName(locale: en) == "Anthropic Slot 2")
        #expect(DataSourceKind.codex.displayName(locale: en) == "Codex")
        #expect(DataSourceKind.codex.displayName(locale: zh) == "Codex")
        #expect(MenuBarMode.logoAndTokens.displayTitle(locale: en) == "Logo & Tokens")
        #expect(MenuBarMode.logoAndTokens.displayTitle(locale: zh) == "图标与今日 token")
    }

    @Test("Round 4 M2/M3: Unknown accounts, daily windows, and unclassified model rows localize dynamically")
    func round4SemanticLocalization() throws {
        let en = Locale(identifier: "en")
        let zh = Locale(identifier: "zh-Hans")

        let dailyAgyJSON = """
        {
          "command": {
            "data": {
              "groups": [
                {
                  "name": "Gemini Models",
                  "buckets": [
                    {
                      "name": "Daily Limit",
                      "id": "day-0",
                      "window": "daily",
                      "remaining_fraction": 0.8,
                      "reset_time": "2026-01-02T00:00:00Z"
                    }
                  ]
                }
              ]
            }
          }
        }
        """
        let dailyAccounts = try AgyQuotaMapper.map(jsonData: Data(dailyAgyJSON.utf8))
        let dailyAccount = try #require(dailyAccounts.first)
        let dailyWindow = try #require(dailyAccount.primaryWindows.first)
        #expect(dailyWindow.kind == .daily)
        #expect(dailyWindow.localizedLabel(locale: en) == "Day")
        #expect(dailyWindow.localizedLabel(locale: zh) == "日")

        let ocxUnknownJSON = """
        {
          "accounts": [
            { "id": "u1", "provider": "unknown", "active": true },
            { "id": "k1", "provider": "unknown", "type": "api-key", "masked": "sk-****1" },
            { "id": "k2", "provider": "unknown", "type": "api-key", "masked": "sk-****2" }
          ]
        }
        """
        let mappedUnknowns = try OcxQuotaMapper.map(jsonData: Data(ocxUnknownJSON.utf8))
        #expect(mappedUnknowns[0].displayNameKind == .vendor)
        #expect(mappedUnknowns[0].localizedDisplayName(locale: en) == "Unclassified")
        #expect(mappedUnknowns[0].localizedDisplayName(locale: zh) == "未归类")
        #expect(mappedUnknowns[1].displayNameKind == .vendorAPIKey)
        let tag = TextSanitizer.providerAccountTag(provider: .unknown, id: "k1")
        #expect(mappedUnknowns[1].localizedDisplayName(locale: en) == "Unclassified API #" + tag)
        #expect(mappedUnknowns[1].localizedDisplayName(locale: zh) == "未归类 API #" + tag)

        let mergedModels = UsageMerger.mergeModels([
            UsageModelRow(
                provider: .unknown,
                model: "",
                requests: 1,
                inputTokens: 10,
                outputTokens: 10,
                cacheReadInputTokens: 0,
                cacheCreationInputTokens: 0,
                totalTokens: 20,
                shareRatio: 1
            )
        ])
        #expect(mergedModels[0].localizedDisplayName(locale: en) == "Unclassified")
        #expect(mergedModels[0].localizedDisplayName(locale: zh) == "未归类")

        let mergedProviders = UsageMerger.mergeProviders([
            UsageProviderRow(
                provider: .unknown,
                requests: 1,
                measuredRequests: 1,
                excludedRequests: 0,
                inputTokens: 10,
                outputTokens: 10,
                cacheReadInputTokens: 0,
                cacheCreationInputTokens: 0,
                excludedCacheCreationTokens: 0,
                cacheObservedInputTokens: nil,
                totalTokens: 20,
                cacheHitRate: nil,
                throughputTokensPerSec: nil,
                timedOutputTokens: 0,
                timedDurationMs: 0,
                shareRatio: 1,
                estimatedCostUsd: nil,
                supplementedCostUsd: 0,
                actualSpendUsd: nil,
                unpricedTokens: 0
            )
        ])
        #expect(mergedProviders[0].localizedDisplayName(locale: en) == "Unclassified")
        #expect(mergedProviders[0].localizedDisplayName(locale: zh) == "未归类")

        let hint = FocusBackupHint(
            accountName: "Unclassified API #k1",
            accountProvider: .unknown,
            accountDisplayNameKind: .vendorAPIKey,
            remainingFraction: 0.75
        )
        #expect(hint.localizedText(locale: en) == "Backup available: Unclassified API #k1 (75% left)")
        #expect(hint.localizedText(locale: zh) == "备用可用：未归类 API #k1 剩 75%")
    }

    @Test("Round 4 L1/L2: QuotaCore plural rules and English phrasing resolve correctly")
    func round4PluralsAndPhrasing() {
        let en = Locale(identifier: "en")
        let zh = Locale(identifier: "zh-Hans")

        let partialOneOne = SourceError.partialRead(failedDatabases: 1, failedDirectories: 1, summary: "")
        #expect(partialOneOne.shortDescription(locale: en) == "Failed 1 DB (1 dir)")
        #expect(partialOneOne.shortDescription(locale: zh) == "部分库读取失败 1 个（目录 1 个）")

        let partialMany = SourceError.partialRead(failedDatabases: 2, failedDirectories: 3, summary: "")
        #expect(partialMany.shortDescription(locale: en) == "Failed 2 DBs (3 dirs)")

        let singleRollout = LocalFileNoteKind.codexRolloutSummary(
            resolved: 1,
            reused: 1,
            missing: 1,
            missingZstd: 1,
            overLimit: 1,
            timedOut: 1,
            failed: 1,
            skippedLines: 1
        )
        #expect(singleRollout.localizedText(locale: en) == "Parsed 1 file / Reused 1 cached file / Missing 1 / Skipped 1 (no zstd) / Skipped 1 (over limit) / Skipped 1 (timed out) / Skipped 1 (failed) / Skipped 1 line")
        #expect(singleRollout.localizedText(locale: zh) == "已解析 1 个文件 / 复用缓存 1 个 / 缺失 1 个 / 缺 zstd 跳过 1 个 / 超限跳过 1 个 / 超时跳过 1 个 / 异常跳过 1 个 / 跳过 1 行")

        let pluralRollout = LocalFileNoteKind.codexRolloutSummary(
            resolved: 2,
            reused: 3,
            missing: 0,
            missingZstd: 0,
            overLimit: 0,
            timedOut: 0,
            failed: 0,
            skippedLines: 0
        )
        #expect(pluralRollout.localizedText(locale: en) == "Parsed 2 files / Reused 3 cached files")

        let singleCovAll = CoreL10n.resource(
            "diagnostics.summary.coverage_all",
            defaultValue: "- All Time: coverage \("100%") (measured \(1)/\(1)) · \(1) days"
        )
        #expect(AppLocalization.string(singleCovAll, locale: en) == "- All Time: coverage 100% (measured 1/1) · 1 day")
        #expect(AppLocalization.string(singleCovAll, locale: zh) == "- 全部：覆盖 100%（测得 1/1）· 天数 1")

        let pluralCovAll = CoreL10n.resource(
            "diagnostics.summary.coverage_all",
            defaultValue: "- All Time: coverage \("90%") (measured \(9)/\(10)) · \(5) days"
        )
        #expect(AppLocalization.string(pluralCovAll, locale: en) == "- All Time: coverage 90% (measured 9/10) · 5 days")

        #expect(SourceDiagnosticKind.ocxToday.localizedLabel(locale: en) == "OpenCodex Usage · Today")
        #expect(SourceDiagnosticKind.ocxSevenDays.localizedLabel(locale: en) == "OpenCodex Usage · Last 7 Days")
        #expect(SourceDiagnosticKind.ocxThirtyDays.localizedLabel(locale: en) == "OpenCodex Usage · Last 30 Days")
        #expect(SourceDiagnosticKind.ocxAll.localizedLabel(locale: en) == "OpenCodex Usage · All Time")
        #expect(CoreL10n.format("panel.error.today_usage", locale: en, "Network Unavailable") == "Today's Usage: Network Unavailable")
        #expect(CoreL10n.format("panel.error.range_usage", locale: en, "Last 7 Days", "Timeout") == "Usage (Last 7 Days): Timeout")
        #expect(CoreL10n.format("detail.agy.banner.token_scan_failed_cached", locale: en, "Parse failed") == "Token scan failed (Parse failed), showing cached data")
    }
}
