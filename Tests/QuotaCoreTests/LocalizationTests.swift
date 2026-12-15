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
        #expect(DataSourceKind.codex.displayName(locale: en) == "Native Codex")
        #expect(DataSourceKind.codex.displayName(locale: zh) == "Codex 原生")
        #expect(MenuBarMode.logoAndTokens.displayTitle(locale: en) == "Logo & Tokens")
        #expect(MenuBarMode.logoAndTokens.displayTitle(locale: zh) == "图标与今日 token")
    }
}
